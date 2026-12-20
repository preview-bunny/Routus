#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
for version in 5 6; do
  echo "Map configuration · Swift $version"
  xcrun swiftc -swift-version "$version" -D DEBUG -default-isolation MainActor \
    -module-cache-path "$build/cache" Routus/Routus/Services/Persistence/KeychainStore.swift \
    Routus/Routus/Services/MapConfiguration/*.swift Tests/MapConfiguration/Checks.swift \
    -o "$build/checks"
  "$build/checks"
done
