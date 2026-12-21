#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

app=Routus/Routus
xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  "$app/Shared/Utilities/GeoMath.swift" "$app/Shared/Models/PlaceSearchModels.swift" \
  "$app/Shared/Models/PlaceModels.swift" "$app/Shared/Models/ActivityTiming.swift" \
  "$app/Services/Network/Place/URLSessionPlaceSearchService.swift" \
  "$app/Shared/Models/RecommendationDetail.swift" \
  "$app/Services/Network/Recommendation/URLSessionRecommendationDetailService.swift" \
  "$app/Shared/Protocols/ServiceProtocols.swift" \
  "$app/Features/WalkingDirections/Navigation/ActivityRouteValidator.swift" \
  Tests/ActivityRouteValidation/Checks.swift -o "$build/checks"
"$build/checks"
