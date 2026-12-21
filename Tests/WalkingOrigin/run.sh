#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../Routus/Routus"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  Shared/Utilities/GeoMath.swift \
  Shared/Models/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Protocols/ServiceProtocols.swift Features/MainMap/Navigation/WalkingOriginRequest.swift \
  Features/MainMap/Navigation/WalkingRoutePreview.swift \
  Features/WalkingDirections/Model/WalkingEndpoint.swift \
  ../../Tests/WalkingOrigin/*.swift -o "$build/checks"
"$build/checks"
