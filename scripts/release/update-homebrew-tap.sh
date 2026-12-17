#!/usr/bin/env bash
# Commit a released cask to the Homebrew tap: `brew install --cask smponi/tap/mauslos`.
#
# Usage: update-homebrew-tap.sh 1.2.3 mauslos.rb
# Env: HOMEBREW_TAP_DEPLOY_KEY (SSH deploy key with write access to the tap repository only),
#      HOMEBREW_TAP (default: Smponi/homebrew-tap), HOMEBREW_TAP_URL (tests: push somewhere else, no key needed)
set -euo pipefail

version="${1:?usage: update-homebrew-tap.sh 1.2.3 mauslos.rb}"
cask="${2:?usage: update-homebrew-tap.sh 1.2.3 mauslos.rb}"
url="${HOMEBREW_TAP_URL:-git@github.com:${HOMEBREW_TAP:-Smponi/homebrew-tap}.git}"

umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [[ -z "${HOMEBREW_TAP_URL:-}" ]]; then
    printf '%s\n' "${HOMEBREW_TAP_DEPLOY_KEY:?HOMEBREW_TAP_DEPLOY_KEY missing}" >"$work/key"
    # GitHub's published host key (https://api.github.com/meta), pinned instead of trusted on first use.
    echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" >"$work/hosts"
    export GIT_SSH_COMMAND="ssh -i $work/key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$work/hosts"
fi

git clone --quiet --depth 1 "$url" "$work/tap"
mkdir -p "$work/tap/Casks"
install -m 0644 "$cask" "$work/tap/Casks/mauslos.rb"
cd "$work/tap"
git add Casks/mauslos.rb
if git diff --cached --quiet; then
    echo "The tap already has Mauslos $version"
    exit 0
fi
git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
    commit --quiet -m "mauslos $version"
git push --quiet origin HEAD
echo "Updated the tap to Mauslos $version"
