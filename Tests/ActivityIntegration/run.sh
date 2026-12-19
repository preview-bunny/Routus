#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

app=Routus/Routus
store="$app/Features/RecommendationsFavorites/Activity"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
extra=()

if [[ $# == 2 && "$1" == --store-ref ]]; then
  ref="$(git rev-parse --verify --end-of-options "$2^{commit}")"
  echo "활동 저장소 연동 검사 · $ref"
  for name in ActivityCompletion ActivityExecution ActivityStore FileActivityStore MonthlySummary
  do
    git show "$ref:$store/$name.swift" > "$build/$name.swift"
  done
  store="$build"
elif [[ $# != 0 ]]; then
  echo "사용법: bash Tests/ActivityIntegration/run.sh [--store-ref <로컬 커밋>]" >&2
  exit 2
fi

if [[ -f "$store/FileActivityStore.swift" ]]; then
  extra=(-D ACTIVITY_STORE "$store"/{ActivityCompletion,ActivityExecution,ActivityStore}.swift
    "$store"/{FileActivityStore,MonthlySummary}.swift Tests/ActivityIntegration/StoreChecks.swift)
else
  echo "③ 저장소 미포함 · 파일 저장 및 복원 검사는 생략합니다."
fi

xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  "$app/Shared/Extensions/GeoMath.swift" "$app/Shared/PlaceSearchModels.swift" \
  "$app/Shared/Models/"{PlaceModels,ActivityTiming,ActivityReminder}.swift \
  "$app/Shared/Services/"{ServiceProtocols,ActivityNotificationService}.swift \
  "$app/Services/URLSessionPlaceSearchService.swift" \
  "$app/Services/Notifications/LocalActivityNotificationService.swift" \
  "$app/Features/WalkingDirections/"{ActivityRouteValidator,ActivityRouteRescheduler}.swift \
  Tests/ActivityRouteRescheduling/Stubs.swift Tests/ActivityIntegration/Checks.swift \
  ${extra[@]+"${extra[@]}"} -o "$build/checks"
"$build/checks" "$build"
