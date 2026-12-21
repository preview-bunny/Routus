#!/bin/bash
set -euo pipefail
tests="$(cd "$(dirname "$0")" && pwd)"
cd "$tests/../../Routus/Routus"
# 카카오 REST 인증은 Lambda에서만 처리한다. 일치한 줄이나 키 값은 출력하지 않는다.
if git grep --untracked -ilE 'restAPIKey|KAKAO_REST_API_KEY|KakaoAK|dapi\.kakao\.com|apis-navi\.kakaomobility\.com' \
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
  sample="Resources/MockData/$name"
  cmp "../../docs/specs/$name" "$sample"
  cp "$sample" "$build/"
done

xcrun swiftc -D DEBUG -default-isolation MainActor -module-cache-path "$build/cache" \
  Services/Persistence/RecentSearchStore.swift \
  Features/PlaceSearch/ViewModel/PlaceSearchViewModel.swift \
  Shared/Utilities/GeoMath.swift Features/MainMap/Map/MapRoutePath.swift \
  Shared/Models/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Protocols/ServiceProtocols.swift \
  Services/Network/Place/URLSessionPlaceSearchService.swift \
  Services/Network/RoutusAPIClient.swift Services/Network/Route/URLSessionRouteService.swift \
  Services/Network/Place/PlaceMapLocationResolver.swift \
  Services/Network/Region/URLSessionRegionService.swift \
  Services/Network/Recommendation/URLSessionRecommendationDetailService.swift \
  Services/Network/Recommendation/RecommendationDetailCache.swift \
  Services/Network/Recommendation/RecommendationDetailBinding.swift \
  Services/Network/Recommendation/RecommendationDetailSession.swift \
  Services/Location/WalkingLocationTracker.swift \
  Services/Network/Route/URLSessionTransitRouteService.swift \
  Features/MainMap/Navigation/WalkingRoutePreview.swift Shared/Utilities/PlaceFormatters.swift \
  Features/WalkingDirections/View/Formatting/RouteDirection+Presentation.swift \
  Features/WalkingDirections/View/Formatting/TransitDetails+Presentation.swift \
  Features/PlaceDetail/Model/PlaceDetail.swift \
  Features/PlaceDetail/ViewModel/PlaceDetailViewModel.swift \
  Shared/Models/RecommendationDetail.swift \
  Shared/Models/ActivityTiming.swift \
  Features/Recommendations/RecommendationDetail/ViewModel/RecommendationDetailViewModel.swift \
  Features/Activity/Model/*.swift \
  Features/Activity/Data/*.swift \
  Features/Activity/{Decision,History,Review}/ViewModel/*.swift \
  Features/MainMap/SearchResults/Model/RecommendationResultsPage.swift \
  Features/Recommendations/QuickSearchConditions/ViewModel/QuickSearchConditionsViewModel.swift \
  Shared/Models/PlaceCategoryGroup.swift \
  Services/Mock/SampleRecommendationDetailService.swift \
  Services/Mock/SamplePlaceSearchService.swift \
  Features/Favorites/Data/{FavoritesEditingStore,CoreDataFavoritesStore}.swift \
  Features/MainMap/ViewModel/{MainMapState,MainMapViewModel}.swift \
  Features/MainMap/Navigation/WalkingRouteProgress.swift \
  Features/MainMap/Debug/{WalkingDebugRecorder,WalkingSimulation}.swift \
  Features/MainMap/Navigation/{WalkingInstructions,WalkingViewport}.swift \
  "$tests"/Field/Replay.swift "$tests"/Simulation/ReplayRoute.swift \
  "$tests"/*.swift -o "$build/checks"
"$build/checks"
