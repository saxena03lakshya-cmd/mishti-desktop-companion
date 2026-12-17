#!/bin/bash
# Renders her 8 moods to docs/poses.jpg (no screen needed).
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build docs
swiftc -swift-version 5 -parse-as-library -O $(ls Sources/*.swift | grep -v main.swift) Tests/Snapshot.swift Tests/SnapshotMain.swift -o build/snapshot
build/snapshot build
sips -Z 1400 -s format jpeg -s formatOptions 85 build/poses.png --out docs/poses.jpg >/dev/null
echo "Saved docs/poses.jpg"
