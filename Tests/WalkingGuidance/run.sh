#!/bin/bash
set -eu
cd "$(dirname "$0")/../../Routus/Routus"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  Shared/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Services/ServiceProtocols.swift Services/URLSessionPlaceSearchService.swift \
  Services/Location/WalkingLocationTracker.swift \
  Features/MainMap/{MainMapState,MainMapViewModel,WalkingRouteProgress,WalkingInstructions,WalkingViewport}.swift \
  ../../Tests/WalkingGuidance/Checks.swift -o "$build/checks"
"$build/checks"
