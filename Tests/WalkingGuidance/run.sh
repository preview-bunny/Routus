#!/bin/bash
set -euo pipefail
tests="$(cd "$(dirname "$0")" && pwd)"
cd "$tests/../../Routus/Routus"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

# UIKit 화면과 한 파일에 있는 순수 Swift 모델만 임시 빌드에 포함한다.
{
  echo 'import Foundation'
  sed -n '/^struct PlaceDetailViewModel {$/,/^}$/p' PlaceDetailViewController.swift
} > "$build/PlaceDetailViewModel.swift"
if ! grep -q '^struct PlaceDetailViewModel ' "$build/PlaceDetailViewModel.swift"; then
  echo 'PlaceDetailViewModel 선언 위치를 확인하세요.' >&2
  exit 1
fi

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  Shared/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Services/ServiceProtocols.swift Services/URLSessionPlaceSearchService.swift \
  Services/Location/WalkingLocationTracker.swift Services/Kakao/KakaoWalkingRouteService.swift \
  Model/PlacesDetail.swift "$build/PlaceDetailViewModel.swift" \
  Features/RecommendationsFavorites/Recommendations/RecommendationResultsPage.swift \
  Features/RecommendationsFavorites/Recommendations/QuickSearchConditionsViewModel.swift \
  Features/MainMap/{MainMapState,MainMapViewModel,WalkingRouteProgress}.swift \
  Features/MainMap/{WalkingInstructions,WalkingViewport}.swift \
  "$tests"/*.swift -o "$build/checks"
"$build/checks"
