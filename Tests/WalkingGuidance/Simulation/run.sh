#!/bin/bash
set -euo pipefail

# 사용자의 다른 시뮬레이터에는 위치를 주입하지 않는다.
device="${1:?테스트 전용으로 부팅한 iOS 시뮬레이터의 UDID를 지정하세요.}"
[[ "$device" =~ ^[0-9A-Fa-f-]{36}$ ]] || exit 2
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here/../../../Routus/Routus"
build="$(mktemp -d)"
app="$build/WalkingProbe.app"
bundle="local.routus.walking-probe"
mkdir "$app"
trap 'rm -rf "$build"' EXIT

python3 - "$here/Seongsu.gpx" "$app" "$bundle" <<'PY'
import json, pathlib, plistlib, sys, xml.etree.ElementTree as ET

source, folder, bundle = sys.argv[1:]
app = pathlib.Path(folder)
points = ET.parse(source).findall("{*}wpt")
route = []
with (app.parent / "points").open("w") as output:
    for point in points:
        lat, lon = float(point.attrib["lat"]), float(point.attrib["lon"])
        print(f"{lat},{lon}", file=output)
        if point.findtext("{*}name") in ("출발", "좌회전", "우회전", "조각 키친"):
            route.append(dict(latitude=lat, longitude=lon))
assert len(route) == 4
(app / "route.json").write_text(json.dumps(route))
(app / "Info.plist").write_bytes(plistlib.dumps(dict(
    CFBundleIdentifier=bundle, CFBundleName="WalkingProbe", CFBundleExecutable="WalkingProbe",
    CFBundlePackageType="APPL", CFBundleVersion="1", CFBundleShortVersionString="1.0",
    MinimumOSVersion="26.0", UIDeviceFamily=[1], UILaunchScreen={},
    NSLocationWhenInUseUsageDescription="모의 보행 경로의 이탈과 도착을 검사합니다."
)))
PY

xcrun swiftc -default-isolation MainActor -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target "$(uname -m)-apple-ios26.0-simulator" -module-cache-path "$build/cache" \
  Shared/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Services/ServiceProtocols.swift Services/Location/WalkingLocationTracker.swift \
  Features/MainMap/{WalkingInstructions,WalkingRouteProgress}.swift \
  "$here/Probe.swift" -o "$app/WalkingProbe"

xcrun simctl install "$device" "$app"
cleanup() {
  xcrun simctl location "$device" clear || true
  xcrun simctl uninstall "$device" "$bundle" || true
  rm -rf "$build"
}
trap cleanup EXIT
xcrun simctl privacy "$device" grant location "$bundle"
xcrun simctl location "$device" set "$(head -1 "$build/points")"
data="$(xcrun simctl get_app_container "$device" "$bundle" data)"
result="$data/Documents/progress.txt"
xcrun simctl launch --terminate-running-process "$device" "$bundle"
for i in {1..20}; do
  [[ -s "$result" ]] && break
  sleep 1
done
[[ -s "$result" ]] || { echo "위치 검사 앱 시작 실패"; exit 1; }

# 약 490m를 가속 재생하며 목적지 반경 안에서도 2초 이상 위치를 수신한다.
xcrun simctl location "$device" start --speed=10 --interval=0.5 - < "$build/points"
for i in {1..75}; do
  if grep -q ' → 도착$' "$result"; then
    cat "$result"
    exit 0
  fi
  sleep 1
done
cat "$result"
echo "예상한 순서로 도착하지 못했습니다."
exit 1
