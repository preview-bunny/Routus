#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

app=Routus/Routus
xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  "$app/Shared/Extensions/GeoMath.swift" "$app/Shared/PlaceSearchModels.swift" \
  "$app/Shared/Models/PlaceModels.swift" "$app/Shared/Models/ActivityTiming.swift" \
  "$app/Shared/Models/ActivityReminder.swift" "$app/Shared/Services/ServiceProtocols.swift" \
  "$app/Shared/Services/ActivityNotificationService.swift" \
  "$app/Services/Notifications/LocalActivityNotificationService.swift" \
  "$app/Features/WalkingDirections/ActivityRouteValidator.swift" \
  "$app/Features/WalkingDirections/ActivityRouteRescheduler.swift" \
  Tests/ActivityRouteRescheduling/Checks.swift -o "$build/checks"
"$build/checks"
