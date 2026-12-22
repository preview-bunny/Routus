#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT

app=Routus/Routus
xcrun swiftc -default-isolation MainActor -module-cache-path "$build/cache" \
  "$app/Shared/Utilities/GeoMath.swift" "$app/Shared/Models/PlaceSearchModels.swift" \
  "$app/Shared/Models/PlaceModels.swift" "$app/Shared/Models/ActivityTiming.swift" \
  "$app/Shared/Models/ActivityReminder.swift" "$app/Shared/Protocols/ServiceProtocols.swift" \
  "$app/Shared/Protocols/ActivityNotificationService.swift" \
  "$app/Services/Notifications/LocalActivityNotificationService.swift" \
  "$app/Features/WalkingDirections/Navigation/ActivityRouteValidator.swift" \
  "$app/Features/WalkingDirections/Navigation/ActivityRouteRescheduler.swift" \
  Tests/ActivityRouteRescheduling/*.swift -o "$build/checks"
"$build/checks"
