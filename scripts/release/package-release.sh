#!/usr/bin/env bash
set -euo pipefail

tag="${1:?usage: package-release.sh v1.2.3}"
version="${tag#v}"
scheme="${SCHEME:-mouseless}"
configuration="${CONFIGURATION:-Release}"
destination="${DESTINATION:-platform=macOS}"
build_dir="${BUILD_DIR:-build/release}"
artifact_path="${build_dir}/Mouseless-${version}.zip"
products_dir="${build_dir}/Products"
derived_data_path="${build_dir}/DerivedData"
app_path="${APP_PATH:-}"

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
        CODE_SIGNING_ALLOWED=NO

    app_path="$(find "${products_dir}/${configuration}" -maxdepth 1 -name "*.app" -print -quit)"
fi

if [[ -z "$app_path" ]]; then
    echo "No .app found for ${configuration} build in ${products_dir}/${configuration}" >&2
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
