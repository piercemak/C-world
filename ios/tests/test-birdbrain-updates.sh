#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
node frontend/scripts/generate-birdbrain.mjs "$dir/feed"
swiftc ios/CWorldIOS/Features/Mac/PerchLearning.swift ios/tests/BirdBrainUpdateTests.swift -o "$dir/check"
"$dir/check" "$dir/feed" "$dir/cache"
