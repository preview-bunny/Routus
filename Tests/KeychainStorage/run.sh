#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
for version in 5 6; do
  echo "Keychain · Swift $version"
  xcrun swiftc -swift-version "$version" -default-isolation MainActor \
    -module-cache-path "$build/cache" Routus/Routus/Services/Persistence/KeychainStore.swift \
    Tests/KeychainStorage/Checks.swift -o "$build/checks"
  "$build/checks"
done
