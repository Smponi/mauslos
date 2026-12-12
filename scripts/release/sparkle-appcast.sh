#!/usr/bin/env bash
# Write the Sparkle appcast for one release (ADR 0014). The app reads it from the `appcast.xml` asset of the latest
# GitHub release, so a single item is enough: Sparkle only needs the newest version.
#
# Usage: sparkle-appcast.sh <app.zip> <download-url> <ed-key-file> [output]   (output default: build/release/appcast.xml)
# Reads version, build number and minimum macOS from the app inside the zip, checks that the app ships the public half
# of the signing key, signs the zip with sign_update.
set -euo pipefail

artifact="${1:?usage: sparkle-appcast.sh app.zip download-url ed-key-file [output]}"
url="${2:?usage: sparkle-appcast.sh app.zip download-url ed-key-file [output]}"
key_file="${3:?usage: sparkle-appcast.sh app.zip download-url ed-key-file [output]}"
output="${4:-build/release/appcast.xml}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ditto -x -k "$artifact" "$work"
app="$(find "$work" -maxdepth 1 -name '*.app' -print -quit)"
if [[ -z "$app" ]]; then
    echo "No .app in $artifact" >&2
    exit 1
fi

plist="$app/Contents/Info.plist"
read_key() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
short_version="$(read_key CFBundleShortVersionString)"
build="$(read_key CFBundleVersion)"
minimum_os="$(read_key LSMinimumSystemVersion)"
name="$(read_key CFBundleName)"
app_key="$(read_key SUPublicEDKey 2>/dev/null || true)"
signing_key="$(swift "$(dirname "$0")/sparkle-public-key.swift" "$key_file")"
if [[ -z "$app_key" || "$app_key" != "$signing_key" ]]; then
    echo "The app's SUPublicEDKey does not match the signing key: installed copies would reject this update" >&2
    exit 1
fi

# sign_update prints: sparkle:edSignature="…" length="…"
signature="$(sign_update "$artifact" --ed-key-file "$key_file")"
if [[ "$signature" != sparkle:edSignature=* ]]; then
    echo "Unexpected sign_update output" >&2
    exit 1
fi
release_page="${url%/download/*}/tag/v${short_version}"
pub_date="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

mkdir -p "$(dirname "$output")"
cat >"$output" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>${name}</title>
    <item>
      <title>${name} ${short_version}</title>
      <pubDate>${pub_date}</pubDate>
      <sparkle:version>${build}</sparkle:version>
      <sparkle:shortVersionString>${short_version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${minimum_os}</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>${release_page}</sparkle:fullReleaseNotesLink>
      <enclosure url="${url}" type="application/octet-stream" ${signature} />
    </item>
  </channel>
</rss>
XML
xmllint --noout "$output"
printf "%s\n" "$output"
