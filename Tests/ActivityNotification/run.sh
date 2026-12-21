#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

sources=(
  Routus/Routus/Shared/Models/ActivityReminder.swift
  Routus/Routus/Shared/Protocols/ActivityNotificationService.swift
  Routus/Routus/Services/Notifications/LocalActivityNotificationService.swift
  Tests/ActivityNotification/Checks.swift
)

# 앱의 Swift 5 언어 모드와 Xcode의 동시성 및 모듈 가져오기 설정을 재현한다.
app_flags=(
  -enable-upcoming-feature DisableOutwardActorInference
  -enable-upcoming-feature InferSendableFromCaptures
  -enable-upcoming-feature GlobalActorIsolatedTypesUsability
  -enable-upcoming-feature InferIsolatedConformances
  -enable-upcoming-feature NonisolatedNonsendingByDefault
  -enable-upcoming-feature MemberImportVisibility
)

run_checks() {
  local version="$1"
  shift
  echo "활동 알림 검사 · Swift $version"
  xcrun swiftc -swift-version "$version" "$@" -default-isolation MainActor \
    -module-cache-path "$build/cache" "${sources[@]}" -o "$build/checks"
  "$build/checks"
}

run_checks 5 "${app_flags[@]}"
run_checks 6
run_checks 5 -D DEBUG "${app_flags[@]}"
run_checks 6 -D DEBUG
