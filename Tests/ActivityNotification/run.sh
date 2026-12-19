#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

xcrun swiftc -swift-version 6 -default-isolation MainActor -module-cache-path "$build/cache" \
  Routus/Routus/Shared/Models/ActivityReminder.swift \
  Routus/Routus/Shared/Services/ActivityNotificationService.swift \
  Routus/Routus/Services/Notifications/LocalActivityNotificationService.swift \
  Tests/ActivityNotification/Checks.swift -o "$build/checks"
"$build/checks"
