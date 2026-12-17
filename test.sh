#!/bin/bash
# Logic tests. Sends a few short test messages to Claude; uses a temporary memory file.
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p build
swiftc -swift-version 5 -parse-as-library -O Sources/{Memory,Brain,ClaudeSession,Face}.swift Tests/Logic.swift -o build/logic-tests
build/logic-tests
