#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

app=Routus/Routus
xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  "$app/Shared/Extensions/GeoMath.swift" "$app/Shared/PlaceSearchModels.swift" \
  "$app/Shared/Models/PlaceModels.swift" "$app/Shared/Models/ActivityTiming.swift" \
  "$app/Services/URLSessionPlaceSearchService.swift" \
  $app/Shared/Models/RecommendationDetail.swift $app/Services/URLSessionRecommendationDetailService.swift \
  "$app/Shared/Services/ServiceProtocols.swift" \
  "$app/Features/WalkingDirections/ActivityRouteValidator.swift" \
  Tests/ActivityRouteValidation/Checks.swift -o "$build/checks"
"$build/checks"
