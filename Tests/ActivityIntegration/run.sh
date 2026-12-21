#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

app=Routus/Routus
feature="$app/Features/RecommendationsFavorites"
store="$feature/Activity"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
extra=()
ref=""

if [[ $# == 2 && "$1" == --store-ref ]]; then
  ref="$(git rev-parse --verify --end-of-options "$2^{commit}")"
  echo "활동 저장소 연동 검사 · $ref"
elif [[ $# != 0 ]]; then
  echo "사용법: bash Tests/ActivityIntegration/run.sh [--store-ref <로컬 커밋>]" >&2
  exit 2
fi

if [[ -n "$ref" || -f "$store/FileActivityStore.swift" ]]; then
  sources=("$store"/{ActivityCompletion,ActivityExecution,ActivityStore,FileActivityStore,MonthlySummary}.swift)
  # 취향 기능 도입 전 커밋도 검사할 수 있도록 지정한 버전에서 의존성을 판별한다.
  if [[ -n "$ref" ]]; then
    preferences="$(git ls-tree --name-only "$ref" -- "$store/ActivityPreferences.swift")"
  elif [[ -f "$store/ActivityPreferences.swift" ]]; then
    preferences="$store/ActivityPreferences.swift"
  else
    preferences=""
  fi
  if [[ -n "$preferences" ]]; then
    sources+=(
      "$preferences"
      "$feature"/Data/{CoreDataFavoritesStore,FavoritesEditingStore,SamplePlaceSearchService}.swift
      "$feature/Resources/PlaceCategoryGroup.swift"
      "$feature/Recommendations/QuickSearchConditionsViewModel.swift"
    )
  fi
  extra=(-D ACTIVITY_STORE Tests/ActivityIntegration/StoreChecks.swift)
  if [[ -z "$ref" ]]; then
    extra+=(
      -D ACTIVITY_NAVIGATION
      "$app/Features/WalkingDirections/Model/ActivityNavigationModel.swift"
      "$store"/{ActivityDecisionViewModel,ActivityReviewViewModel}.swift
      Tests/ActivityIntegration/NavigationChecks.swift
    )
  fi
  for source in "${sources[@]}"; do
    if [[ -n "$ref" ]]; then
      git show "$ref:$source" > "$build/${source##*/}"
      source="$build/${source##*/}"
    fi
    extra+=("$source")
  done
else
  echo "③ 저장소 미포함 · 파일 저장 및 복원 검사는 생략합니다."
fi

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  "$app/Shared/Utilities/GeoMath.swift" "$app/Shared/Models/PlaceSearchModels.swift" \
  "$app/Shared/Models/"{PlaceModels,ActivityTiming,ActivityReminder}.swift \
  "$app/Shared/Protocols/"{ServiceProtocols,ActivityNotificationService}.swift \
  "$app/Services/Network/Place/URLSessionPlaceSearchService.swift" \
  $app/Shared/Models/RecommendationDetail.swift $app/Services/Network/Recommendation/URLSessionRecommendationDetailService.swift \
  "$app/Services/Notifications/LocalActivityNotificationService.swift" \
  "$app/Features/WalkingDirections/Navigation/"{ActivityRouteValidator,ActivityRouteRescheduler}.swift \
  Tests/ActivityRouteRescheduling/Stubs.swift Tests/ActivityIntegration/Checks.swift \
  ${extra[@]+"${extra[@]}"} -o "$build/checks"
"$build/checks" "$build"
