#!/usr/bin/env bash
set -euo pipefail

tag="${1:?usage: package-release.sh v1.2.3}"
version="${tag#v}"
scheme="${SCHEME:-mouseless}"
configuration="${CONFIGURATION:-Release}"
destination="${ARCHIVE_DESTINATION:-generic/platform=macOS}"
build_dir="${BUILD_DIR:-build/release}"
archive_path="${build_dir}/Mouseless.xcarchive"
artifact_path="${build_dir}/Mouseless-${version}.zip"

case "$build_dir" in
    "" | "." | "/")
        echo "Unsafe BUILD_DIR: $build_dir" >&2
        exit 1
        ;;
esac

rm -rf "$build_dir"
mkdir -p "$build_dir"

xcodebuild archive \
    -scheme "$scheme" \
    -configuration "$configuration" \
    -destination "$destination" \
    -archivePath "$archive_path" \
    SKIP_INSTALL=NO

app_path="$(find "${archive_path}/Products/Applications" -maxdepth 1 -name "*.app" -print -quit)"
if [[ -z "$app_path" ]]; then
    echo "No .app found in archive: ${archive_path}/Products/Applications" >&2
    exit 1
fi

if [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
    ditto -c -k --keepParent "$app_path" "$artifact_path"
    xcrun notarytool submit "$artifact_path" \
        --apple-id "$APPLE_ID" \
        --team-id "$APPLE_TEAM_ID" \
        --password "$APPLE_APP_SPECIFIC_PASSWORD" \
        --wait
    xcrun stapler staple "$app_path"
    rm -f "$artifact_path"
else
    echo "Notarization skipped: APPLE_ID, APPLE_TEAM_ID, or APPLE_APP_SPECIFIC_PASSWORD missing." >&2
fi

ditto -c -k --keepParent "$app_path" "$artifact_path"
shasum -a 256 "$artifact_path" > "${artifact_path}.sha256"

printf "%s\n" "$artifact_path"
