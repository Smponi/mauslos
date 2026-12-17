#!/usr/bin/env bash
# Sign the unsigned release app with Developer ID, notarize it, staple the ticket, zip it (ADR 0015).
#
# Usage: sign-release.sh <unsigned.zip> <output.zip>      writes <output.zip> and <output.zip>.sha256
#
# Certificate, one of:
#   DEVELOPER_ID_P12_BASE64 + DEVELOPER_ID_P12_PASSWORD   CI: imported into a throwaway keychain, deleted on exit
#   (neither)                                             local: the Developer ID identity in your keychain
# Notarization, one of:
#   NOTARY_KEY_P8_BASE64 + NOTARY_KEY_ID + NOTARY_ISSUER_ID   CI: App Store Connect API key
#   NOTARY_PROFILE                                            local: `xcrun notarytool store-credentials` profile
# Dry run without any key: SIGN_IDENTITY=- NOTARIZE=0 (ad hoc; checks order and structure, not for distribution).
set -euo pipefail

input="${1:?usage: sign-release.sh unsigned.zip output.zip}"
output="${2:?usage: sign-release.sh unsigned.zip output.zip}"
# Part of every installed copy's code identity: another team means every user has to grant Accessibility again.
team_id="B8Q6RF7J4S"
identity="${SIGN_IDENTITY:-}"
notarize="${NOTARIZE:-1}"

umask 077
work="$(mktemp -d)"
keychain=""
original_keychains=()

cleanup() {
    if [[ -n "$keychain" ]]; then
        security list-keychains -d user -s "${original_keychains[@]}" || true
        security delete-keychain "$keychain" || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

fail() {
    echo "error: $*" >&2
    exit 1
}

import_certificate() {
    local p12="$work/certificate.p12" keychain_password line
    : "${DEVELOPER_ID_P12_PASSWORD:?DEVELOPER_ID_P12_PASSWORD missing}"
    base64 --decode <<<"$DEVELOPER_ID_P12_BASE64" >"$p12"
    keychain_password="$(uuidgen)"
    while IFS= read -r line; do
        line="${line#*\"}"
        original_keychains+=("${line%\"*}")
    done < <(security list-keychains -d user)
    keychain="$work/release.keychain-db"
    security create-keychain -p "$keychain_password" "$keychain"
    security set-keychain-settings -lut 7200 "$keychain"
    security unlock-keychain -p "$keychain_password" "$keychain"
    security import "$p12" -k "$keychain" -f pkcs12 -P "$DEVELOPER_ID_P12_PASSWORD" -T /usr/bin/codesign
    rm -f "$p12"
    # Lets codesign use the key without a dialog nobody can answer on a runner.
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
    security list-keychains -d user -s "$keychain" "${original_keychains[@]}"
}

find_identity() {
    local arguments=(-v -p codesigning)
    [[ -n "$keychain" ]] && arguments+=("$keychain")
    # SHA-1 instead of the name: unambiguous when the same certificate sits in two keychains.
    identity="$(security find-identity "${arguments[@]}" |
        awk -v team="($team_id)" '/"Developer ID Application: / && index($0, team) && !found { print $2; found = 1 }')"
    [[ -n "$identity" ]] || fail "no valid 'Developer ID Application' identity of team $team_id"
}

sign() {
    local timestamp=--timestamp
    [[ "$identity" == "-" ]] && timestamp=--timestamp=none
    codesign --force --options runtime "$timestamp" --sign "$identity" "$@"
}

# Inside out, never --deep: --deep would give every nested tool the app's options and drop Downloader's entitlements
# (https://sparkle-project.org/documentation/sandboxing/#code-signing).
sign_app() {
    local sparkle="$app/Contents/Frameworks/Sparkle.framework"
    sign "$sparkle/Versions/B/XPCServices/Installer.xpc"
    sign --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
    sign "$sparkle/Versions/B/Autoupdate"
    sign "$sparkle/Versions/B/Updater.app"
    sign "$sparkle"
    sign "$app"
}

# Every Mach-O, so that code added later (a new framework, a helper) cannot ship with a foreign or ad-hoc signature.
verify_signatures() {
    local file details count=0
    codesign --verify --deep --strict --verbose=2 "$app"
    while IFS= read -r -d '' file; do
        [[ "$(file -b "$file")" == *Mach-O* ]] || continue
        count=$((count + 1))
        details="$(codesign --display --verbose=4 "$file" 2>&1)"
        grep -Eq '^CodeDirectory .*flags=.*runtime' <<<"$details" || fail "no Hardened Runtime: $file"
        [[ "$identity" == "-" ]] && continue
        grep -q "^TeamIdentifier=${team_id}\$" <<<"$details" || fail "not signed by team $team_id: $file"
        grep -q '^Timestamp=' <<<"$details" || fail "no secure timestamp: $file"
    done < <(find "$app" -type f -print0)
    [[ "$count" -gt 0 ]] || fail "no executable code found in $app"
    echo "Verified $count signed binaries"
}

notarize_app() {
    local upload="$work/notarize.zip" result="$work/notary.json" credentials id status
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        credentials=(--keychain-profile "$NOTARY_PROFILE")
    else
        : "${NOTARY_KEY_P8_BASE64:?NOTARY_KEY_P8_BASE64 missing}"
        base64 --decode <<<"$NOTARY_KEY_P8_BASE64" >"$work/notary.p8"
        credentials=(
            --key "$work/notary.p8"
            --key-id "${NOTARY_KEY_ID:?NOTARY_KEY_ID missing}"
            --issuer "${NOTARY_ISSUER_ID:?NOTARY_ISSUER_ID missing}"
        )
    fi
    ditto -c -k --keepParent "$app" "$upload"
    # notarytool also exits 0 for a rejected app: the status in the result decides.
    xcrun notarytool submit "$upload" "${credentials[@]}" --wait --timeout 45m --output-format json >"$result" ||
        { cat "$result" >&2; fail "notarytool submit failed"; }
    id="$(plutil -extract id raw -o - "$result")"
    status="$(plutil -extract status raw -o - "$result")"
    echo "Notarization $id: $status"
    if [[ "$status" != "Accepted" ]]; then
        xcrun notarytool log "$id" "${credentials[@]}" >&2 || true
        fail "Apple did not accept the app"
    fi
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    codesign --verify --strict --check-notarization -R='notarized' --verbose=2 "$app"
}

ditto -x -k "$input" "$work/app"
app="$(find "$work/app" -maxdepth 1 -name '*.app' -print -quit)"
[[ -n "$app" ]] || fail "no .app in $input"

[[ -n "${DEVELOPER_ID_P12_BASE64:-}" ]] && import_certificate
[[ -n "$identity" ]] || find_identity
[[ "$identity" != "-" || "$notarize" == "0" ]] || fail "an ad-hoc signed app cannot be notarized"

sign_app
verify_signatures
if [[ "$notarize" == "1" ]]; then
    notarize_app
else
    echo "warning: not notarized (NOTARIZE=$notarize), do not distribute" >&2
fi

# Zip only now: the stapled ticket is part of the bundle.
mkdir -p "$(dirname "$output")"
rm -f "$output"
ditto -c -k --keepParent "$app" "$output"
(cd "$(dirname "$output")" && shasum -a 256 "$(basename "$output")" >"$(basename "$output").sha256")
chmod 644 "$output" "$output.sha256"
printf '%s\n' "$output"
