#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
for version in 5 6; do
  for mode in Debug Release; do
    echo "Map configuration · Swift $version · $mode"
    flags=(-O)
    if [[ "$mode" == Debug ]]; then flags=(-D DEBUG -Onone); fi
    xcrun swiftc -swift-version "$version" "${flags[@]}" -default-isolation MainActor \
      -module-cache-path "$build/cache" Routus/Routus/Services/Persistence/KeychainStore.swift \
      Routus/Routus/Services/MapConfiguration/*.swift Tests/MapConfiguration/Checks.swift \
      -o "$build/checks"
    "$build/checks"
  done
done
