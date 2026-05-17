#!/usr/bin/env bash
set -euo pipefail

version="${1:?usage: homebrew-cask.sh 1.2.3 artifact.zip [download-url] [output-file]}"
artifact="${2:?usage: homebrew-cask.sh 1.2.3 artifact.zip [download-url] [output-file]}"
repository="${GITHUB_REPOSITORY:-philipp/mouseless}"
download_url="${3:-https://github.com/${repository}/releases/download/v${version}/Mouseless-${version}.zip}"
output="${4:-build/release/mouseless.rb}"

if [[ ! -f "$artifact" ]]; then
    echo "Artifact not found: $artifact" >&2
    exit 1
fi

sha256="$(shasum -a 256 "$artifact" | awk '{ print $1 }')"
app_bundle_name="${APP_BUNDLE_NAME:-mouseless.app}"

mkdir -p "$(dirname "$output")"

cat > "$output" <<CASK
cask "mouseless" do
  version "${version}"
  sha256 "${sha256}"

  url "${download_url}"
  name "Mouseless"
  desc "Keyboard-driven macOS input tool"
  homepage "https://mouseless.app"

  app "${app_bundle_name}"

  auto_updates true
end
CASK

printf "%s\n" "$sha256"
