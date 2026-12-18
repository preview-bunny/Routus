#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  Routus/Routus/Shared/Models/ActivityTiming.swift \
  Tests/ActivityTiming/Checks.swift -o "$build/checks"
"$build/checks"
