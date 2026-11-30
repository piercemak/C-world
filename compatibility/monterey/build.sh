#!/bin/bash
set -euo pipefail
compat="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$compat/../.." && pwd)"
output="${1:-$root/dist/monterey}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
stage="$(mktemp -d "${TMPDIR:-/tmp}/seedspace-monterey.XXXXXX")"
printf 'Build workspace: %s\n' "$stage"
mkdir -p "$stage/ios"
cp -R "$root/CWorldIOS" "$stage/"
for dir in CWorldIOS LocalMac Shared CWorldWatchingWidget; do cp -R "$root/ios/$dir" "$stage/ios/"; done
ln -s "$root/frontend" "$stage/frontend"
cd "$stage"
git apply --check "$compat/catalyst.patch"
git apply "$compat/catalyst.patch"
python3 "$compat/desktop-fallbacks.py" ios/CWorldIOS/Features/Mac/MacDesktopView.swift
git apply "$compat/layout.patch"
git apply "$compat/pagination.patch"
CWORLD_MONTEREY_PROJECT="$stage" bash "$root/ios/scripts/package-local-mac.sh" "$output"
