#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

app=Routus/Routus
features="$app/Features"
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

# 폴더 개편 전 커밋도 --store-ref로 검사할 수 있다.
model="$features/Activity/Model"
store="$features/Activity/Data"
favorites="$features/Favorites/Data"
sample="$app/Services/Mock/SamplePlaceSearchService.swift"
categories="$app/Shared/Models/PlaceCategoryGroup.swift"
conditions="$features/Recommendations/QuickSearchConditions/ViewModel/QuickSearchConditionsViewModel.swift"
legacy="$features/RecommendationsFavorites"
if [[ -n "$ref" ]] && git cat-file -e "$ref:$legacy/Activity/FileActivityStore.swift" 2>/dev/null; then
  model="$legacy/Activity"
  store="$legacy/Activity"
  favorites="$legacy/Data"
  sample="$legacy/Data/SamplePlaceSearchService.swift"
  categories="$legacy/Resources/PlaceCategoryGroup.swift"
  conditions="$legacy/Recommendations/QuickSearchConditionsViewModel.swift"
fi

if [[ -n "$ref" || -f "$store/FileActivityStore.swift" ]]; then
  sources=(
    "$model"/{ActivityCompletion,ActivityExecution,MonthlySummary}.swift
    "$store"/{ActivityStore,FileActivityStore}.swift
  )
  preferences="$model/ActivityPreferences.swift"
  if [[ -n "$ref" ]]; then
    preferences="$(git ls-tree --name-only "$ref" -- "$preferences")"
  elif [[ ! -f "$preferences" ]]; then
    preferences=""
  fi
  if [[ -n "$preferences" ]]; then
    sources+=(
      "$preferences"
      "$favorites"/{CoreDataFavoritesStore,FavoritesEditingStore}.swift
      "$sample" "$categories" "$conditions"
    )
  fi
  extra=(-D ACTIVITY_STORE Tests/ActivityIntegration/StoreChecks.swift)
  if [[ -z "$ref" ]]; then
    extra+=(
      -D ACTIVITY_NAVIGATION
      "$app/Features/WalkingDirections/Model/ActivityNavigationModel.swift"
      "$features/Activity/Decision/ViewModel/ActivityDecisionViewModel.swift"
      "$features/Activity/Review/ViewModel/ActivityReviewViewModel.swift"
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
  "$app/Shared/Models/RecommendationDetail.swift" \
  "$app/Services/Network/Recommendation/URLSessionRecommendationDetailService.swift" \
  "$app/Services/Notifications/LocalActivityNotificationService.swift" \
  "$app/Features/WalkingDirections/Navigation/"{ActivityRouteValidator,ActivityRouteRescheduler}.swift \
  Tests/ActivityRouteRescheduling/Stubs.swift Tests/ActivityIntegration/Checks.swift \
  ${extra[@]+"${extra[@]}"} -o "$build/checks"
"$build/checks" "$build"
