#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../Routus/Routus"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  Services/URLSessionPlaceSearchService.swift Shared/Extensions/GeoMath.swift Shared/PlaceSearchModels.swift \
  Shared/Models/RecommendationDetail.swift Services/URLSessionRecommendationDetailService.swift \
  Shared/Models/ActivityTiming.swift Services/RecommendationDetailCache.swift \
  Services/RecommendationDetailBinding.swift Services/RecommendationDetailSession.swift \
  Shared/Models/PlaceModels.swift Shared/Services/ServiceProtocols.swift \
  Features/RecommendationsFavorites/Activity/*.swift \
  Features/RecommendationsFavorites/Favorites/FavoritesViewModel.swift \
  Features/RecommendationsFavorites/Data/SamplePlaceSearchService.swift \
  Features/RecommendationsFavorites/Resources/PlaceCategoryGroup.swift \
  Features/RecommendationsFavorites/Recommendations/RecommendationDetailViewModel.swift \
  Features/RecommendationsFavorites/Recommendations/QuickSearchConditionsViewModel.swift \
  Features/RecommendationsFavorites/Data/{CoreDataFavoritesStore,FavoritesEditingStore}.swift \
  ../../Tests/RecommendationsFavorites/*.swift -o "$build/checks"
"$build/checks" "$build"
