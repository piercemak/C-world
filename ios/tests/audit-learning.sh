#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir="$(mktemp -d)"
trap 'rm -f "$dir/runner" "$dir"/*.tsv; rmdir "$dir"' EXIT
swiftc -O ios/CWorldIOS/Features/Mac/PerchLearning.swift ios/tests/BirdBrainAudit.swift -o "$dir/runner"
for scenario in global ny scrub; do
    "$dir/runner" "$scenario" > "$dir/bb90-$scenario.tsv"
    node frontend/scripts/audit-birdbrain-learning.mjs simulate "$scenario" > "$dir/web90-$scenario.tsv"
done
node frontend/scripts/audit-birdbrain-learning.mjs report "$dir"
