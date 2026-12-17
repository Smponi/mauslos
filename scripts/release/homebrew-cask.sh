#!/usr/bin/env bash
# Write the Homebrew cask for one release. It ships as a release asset; the `homebrew` job copies it into the tap.
#
# Usage: homebrew-cask.sh 1.2.3 Mauslos-1.2.3.zip [output-file]     (output default: build/release/mauslos.rb)
# Prints the SHA-256 of the zip.
set -euo pipefail

version="${1:?usage: homebrew-cask.sh 1.2.3 artifact.zip [output-file]}"
artifact="${2:?usage: homebrew-cask.sh 1.2.3 artifact.zip [output-file]}"
output="${3:-build/release/mauslos.rb}"
repository="${GITHUB_REPOSITORY:-Smponi/mauslos}"

if [[ ! -f "$artifact" ]]; then
    echo "Artifact not found: $artifact" >&2
    exit 1
fi

sha256="$(shasum -a 256 "$artifact" | awk '{ print $1 }')"
mkdir -p "$(dirname "$output")"

# auto_updates: Sparkle updates the app itself, so `brew upgrade` leaves it alone unless asked with --greedy.
cat > "$output" <<CASK
cask "mauslos" do
  version "${version}"
  sha256 "${sha256}"

  url "https://github.com/${repository}/releases/download/v#{version}/Mauslos-#{version}.zip"
  name "Mauslos"
  desc "Click, drag and scroll with the keyboard instead of the mouse"
  homepage "https://github.com/${repository}"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :tahoe

  app "Mauslos.app"

  uninstall quit: "com.smponi.mauslos"

  zap trash: [
    "~/Library/Caches/com.smponi.mauslos",
    "~/Library/HTTPStorages/com.smponi.mauslos",
    "~/Library/Preferences/com.smponi.mauslos.plist",
  ]
end
CASK

printf "%s\n" "$sha256"
