#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../Routus/Routus"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  Services/Network/Place/URLSessionPlaceSearchService.swift \
  Shared/Utilities/GeoMath.swift \
  Shared/Models/PlaceSearchModels.swift \
  Shared/Models/RecommendationDetail.swift \
  Services/Network/Recommendation/URLSessionRecommendationDetailService.swift \
  Shared/Models/ActivityTiming.swift \
  Services/Network/Recommendation/RecommendationDetailCache.swift \
  Services/Network/Recommendation/RecommendationDetailBinding.swift \
  Services/Network/Recommendation/RecommendationDetailSession.swift \
  Shared/Models/PlaceModels.swift Shared/Protocols/ServiceProtocols.swift \
  Features/Activity/Model/*.swift \
  Features/Activity/Data/*.swift \
  Features/Activity/{Decision,History,Review}/ViewModel/*.swift \
  Features/Favorites/ViewModel/FavoritesViewModel.swift \
  Services/Mock/SamplePlaceSearchService.swift \
  Shared/Models/PlaceCategoryGroup.swift \
  Features/Recommendations/RecommendationDetail/ViewModel/RecommendationDetailViewModel.swift \
  Features/Recommendations/QuickSearchConditions/ViewModel/QuickSearchConditionsViewModel.swift \
  Features/Favorites/Data/{CoreDataFavoritesStore,FavoritesEditingStore}.swift \
  ../../Tests/RecommendationsFavorites/*.swift -o "$build/checks"
"$build/checks" "$build"
