#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
features=Routus/Routus/Features
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  "$features"/Activity/Model/{ActivityCompletion,MonthlySummary}.swift \
  "$features/Activity/MonthlySummary/ViewModel/MonthlySummaryViewModel.swift" \
  Tests/MonthlySummary/Checks.swift -o "$build/checks"
TZ=America/Los_Angeles "$build/checks"
