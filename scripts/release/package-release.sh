#!/usr/bin/env bash
set -euo pipefail

tag="${1:?usage: package-release.sh v1.2.3}"
version="${tag#v}"
scheme="${SCHEME:-mauslos}"
configuration="${CONFIGURATION:-Release}"
destination="${DESTINATION:-platform=macOS}"
build_dir="${BUILD_DIR:-build/release}"
artifact_path="${build_dir}/Mauslos-${version}.zip"
products_dir="${build_dir}/Products"
derived_data_path="${build_dir}/DerivedData"
app_path="${APP_PATH:-}"
# CFBundleVersion must grow with every release (Sparkle compares it): commit count of the tagged tree unless given.
build_number="${BUILD_NUMBER:-$(git rev-list --count HEAD)}"

case "$build_dir" in
    "" | "." | "/")
        echo "Unsafe BUILD_DIR: $build_dir" >&2
        exit 1
        ;;
esac

rm -rf "$build_dir"
mkdir -p "$build_dir"

if [[ -z "$app_path" ]]; then
    xcodebuild build \
        -quiet \
        -scheme "$scheme" \
        -configuration "$configuration" \
        -destination "$destination" \
        -derivedDataPath "$derived_data_path" \
        SYMROOT="$products_dir" \
        MARKETING_VERSION="$version" \
        CURRENT_PROJECT_VERSION="$build_number" \
        CODE_SIGNING_ALLOWED=NO

    app_path="$(find "${products_dir}/${configuration}" -maxdepth 1 -name "*.app" -print -quit)"
fi

if [[ -z "$app_path" ]]; then
    echo "No .app found for ${configuration} build in ${products_dir}/${configuration}" >&2
    exit 1
fi

info_plist="${app_path}/Contents/Info.plist"
built_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info_plist")"
if [[ "$built_version" != "$version" ]]; then
    echo "Version mismatch: tag says ${version}, app says ${built_version}" >&2
    exit 1
fi

# A release without the update key could never verify its successor (ADR 0014). Local test packaging may opt out.
update_key="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$info_plist" 2>/dev/null || true)"
if [[ -z "$update_key" && "${REQUIRE_UPDATE_KEY:-1}" == "1" ]]; then
    echo "No SUPublicEDKey in the app: set SPARKLE_PUBLIC_ED_KEY in Configs/Updates.xcconfig" >&2
    echo "(local test packaging only: REQUIRE_UPDATE_KEY=0)" >&2
    exit 1
fi

if [[ "${ADHOC_SIGN:-1}" == "1" ]]; then
    codesign --force --deep --sign - "$app_path"
else
    echo "Ad-hoc signing skipped: ADHOC_SIGN=0" >&2
fi

ditto -c -k --keepParent "$app_path" "$artifact_path"
shasum -a 256 "$artifact_path" > "${artifact_path}.sha256"

printf "%s\n" "$artifact_path"
