#!/usr/bin/env bash
set -euo pipefail

tag="${1:?usage: extract-release-notes.sh v1.2.3 [output-file]}"
version="${tag#v}"
output="${2:-}"

release_file="landing/src/data/releases/v${version}.md"
# A release candidate (v1.2.3-rc.1) shows the notes of the version it rehearses unless it has its own file.
if [[ ! -f "$release_file" ]]; then
    release_file="landing/src/data/releases/v${version%%-*}.md"
fi

if [[ ! -f "$release_file" ]]; then
    echo "No changelog entry found for ${tag}." >&2
    echo "Expected landing/src/data/releases/v${version}.md" >&2
    exit 1
fi

notes="$(awk '
    BEGIN { in_frontmatter = 0 }
    NR == 1 && $0 == "---" { in_frontmatter = 1; next }
    in_frontmatter && $0 == "---" { in_frontmatter = 0; next }
    !in_frontmatter { print }
' "$release_file")"

if [[ -n "$output" ]]; then
    mkdir -p "$(dirname "$output")"
    printf "%s\n" "$notes" > "$output"
else
    printf "%s\n" "$notes"
fi
