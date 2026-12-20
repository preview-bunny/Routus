#!/bin/bash
set -euo pipefail
tests="$(cd "$(dirname "$0")" && pwd)"
cd "$tests/../../Routus/Routus"
# 카카오 REST 인증은 Lambda에서만 처리한다. 일치한 줄이나 키 값은 출력하지 않는다.
if git grep -ilE 'restAPIKey|KAKAO_REST_API_KEY|KakaoAK|dapi\.kakao\.com|apis-navi\.kakaomobility\.com' \
  -- '*.swift'; then
  echo "FAIL iOS 카카오 REST 키 또는 직접 호출 발견" >&2
  exit 1
elif [[ $? != 1 ]]; then
  echo "FAIL iOS 카카오 REST 의존성 검사 실행 오류" >&2
  exit 1
fi
echo "PASS iOS 카카오 REST 키 및 직접 호출 없음"

build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
for name in recommendation-cases.json recommendation-detail-cases.json; do
  sample="Features/RecommendationsFavorites/Resources/$name"
  cmp "../../docs/specs/$name" "$sample"
  cp "$sample" "$build/"
done

xcrun swiftc -D DEBUG -default-isolation MainActor -module-cache-path "$build/cache" \
  Services/Persistence/RecentSearchStore.swift Features/PlaceSearch/PlaceSearchViewModel.swift \
  Shared/Extensions/GeoMath.swift Features/MainMap/Map/MapRoutePath.swift \
  Shared/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Services/ServiceProtocols.swift Services/URLSessionPlaceSearchService.swift \
  Services/RoutusAPIClient.swift Services/URLSessionRouteService.swift \
  Services/PlaceMapLocationResolver.swift \
  Services/URLSessionRegionService.swift Services/URLSessionRecommendationDetailService.swift \
  Services/RecommendationDetailCache.swift \
  Services/RecommendationDetailBinding.swift Services/RecommendationDetailSession.swift \
  Services/Location/WalkingLocationTracker.swift \
  Services/URLSessionTransitRouteService.swift \
  Features/MainMap/WalkingRoutePreview.swift Shared/Extensions/PlaceFormatters.swift \
  Features/WalkingDirections/RouteDirection+Presentation.swift \
  Features/WalkingDirections/TransitDetails+Presentation.swift \
  Features/PlaceDetail/{PlacesDetail,PlaceDetailViewModel}.swift \
  Shared/Models/RecommendationDetail.swift \
  Shared/Models/ActivityTiming.swift \
  Features/RecommendationsFavorites/Recommendations/RecommendationDetailViewModel.swift \
  Features/RecommendationsFavorites/Activity/*.swift \
  Features/RecommendationsFavorites/Recommendations/RecommendationResultsPage.swift \
  Features/RecommendationsFavorites/Recommendations/QuickSearchConditionsViewModel.swift \
  Features/RecommendationsFavorites/Resources/PlaceCategoryGroup.swift \
  Features/RecommendationsFavorites/Data/SampleRecommendationDetailService.swift \
  Features/RecommendationsFavorites/Data/{SamplePlaceSearchService,FavoritesEditingStore,CoreDataFavoritesStore}.swift \
  Features/MainMap/{MainMapState,MainMapViewModel,WalkingRouteProgress}.swift \
  Features/MainMap/Debug/{WalkingDebugRecorder,WalkingSimulation}.swift \
  Features/MainMap/{WalkingInstructions,WalkingViewport}.swift \
  "$tests"/Field/Replay.swift "$tests"/Simulation/ReplayRoute.swift \
  "$tests"/*.swift -o "$build/checks"
"$build/checks"
