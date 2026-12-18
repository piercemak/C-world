#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir="$(mktemp -d)"
trap 'rm -f "$dir/verify"; rmdir "$dir"' EXIT
swiftc ios/CWorldIOS/Features/Mac/PerchLearning.swift ios/tests/PerchLearningTests.swift -o "$dir/verify"
"$dir/verify" frontend/src/components/perch/catalog.json frontend/public/perch/atlas.json
