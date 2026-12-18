#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../Routus/Routus"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  Shared/Extensions/GeoMath.swift Shared/PlaceSearchModels.swift \
  Shared/Models/PlaceModels.swift Shared/Services/ServiceProtocols.swift \
  Features/RecommendationsFavorites/Activity/{ActivityCompletion,MonthlySummary}.swift \
  Features/RecommendationsFavorites/Data/{CoreDataFavoritesStore,FavoritesEditingStore}.swift \
  ../../Tests/RecommendationsFavorites/*.swift -o "$build/checks"
"$build/checks" "$build"
