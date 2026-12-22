#!/bin/bash
set -euo pipefail

# 사용자의 다른 시뮬레이터에는 위치를 주입하지 않는다.
device="${1:?테스트 전용으로 부팅한 iOS 시뮬레이터의 UDID를 지정하세요.}"
[[ "$device" =~ ^[0-9A-Fa-f-]{36}$ ]] || exit 2
here="$(cd "$(dirname "$0")" && pwd)"
gpx="${2:-$here/Seongsu.gpx}"
output="${3:-}"
speed="${4:-10}"
if [[ -n "$output" ]]; then
  [[ "$output" = *.csv && ! -e "$output" && ! -e "${output%.csv}.md" ]] || {
    echo "CSV와 보고서를 새로 저장할 .csv 경로를 지정하세요."
    exit 2
  }
  [[ "$output" = /* ]] || output="$PWD/$output"
fi
[[ "$gpx" = /* ]] || gpx="$PWD/$gpx"
cd "$here/../../../Routus/Routus"
build="$(mktemp -d)"
app="$build/WalkingProbe.app"
bundle="local.routus.walking-probe"
mkdir "$app"
trap 'rm -rf "$build"' EXIT

python3 - "$gpx" "$app" "$bundle" "$speed" <<'PY'
import json, math, pathlib, plistlib, sys, xml.etree.ElementTree as ET

source, folder, bundle, speed = sys.argv[1:]
speed = float(speed)
if not 0 < speed <= 10:
    sys.exit("속도 범위는 0 초과 10m/s 이하입니다.")
app = pathlib.Path(folder)
points = ET.parse(source).findall("{*}wpt")
route = []
with (app.parent / "points").open("w") as output:
    for point in points:
        lat, lon = float(point.attrib["lat"]), float(point.attrib["lon"])
        print(f"{lat},{lon}", file=output)
        if point.findtext("{*}name") in ("출발", "좌회전", "우회전", "조각 키친"):
            route.append(dict(latitude=lat, longitude=lon))
if len(route) == 4:
    payload = dict(origin=route[0], destination=route[-1], coordinates=route,
                   distance=0, seconds=270, guidance={})
else:
    payload = json.loads(pathlib.Path(source).with_suffix(".json").read_text())
(app / "route.json").write_text(json.dumps(payload))
xy = [(float(p.attrib["lat"]), float(p.attrib["lon"])) for p in points]
length = sum(math.hypot((a-c)*111320, (b-d)*88200)
             for (a,b),(c,d) in zip(xy, xy[1:]))
(app.parent / "timeout").write_text(str(math.ceil(length/speed)+25))
(app / "Info.plist").write_bytes(plistlib.dumps(dict(
    CFBundleIdentifier=bundle, CFBundleName="WalkingProbe", CFBundleExecutable="WalkingProbe",
    CFBundlePackageType="APPL", CFBundleVersion="1", CFBundleShortVersionString="1.0",
    MinimumOSVersion="26.0", UIDeviceFamily=[1], UILaunchScreen={},
    NSLocationWhenInUseUsageDescription="모의 보행 경로의 이탈과 도착을 검사합니다."
)))
PY

xcrun --sdk iphonesimulator swiftc -D DEBUG -default-isolation MainActor \
  -target "$(uname -m)-apple-ios26.0-simulator" -module-cache-path "$build/cache" \
  Shared/Models/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Protocols/ServiceProtocols.swift Services/Location/WalkingLocationTracker.swift \
  Features/MainMap/Navigation/{WalkingInstructions,WalkingRouteProgress}.swift \
  Shared/Utilities/GeoMath.swift Features/MainMap/Map/MapRoutePath.swift \
  Features/MainMap/Debug/WalkingDebugRecorder.swift "$here/ReplayRoute.swift" \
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

# 경로 길이와 재생 속도에 맞춰 제한 시간을 정한다.
timeout=$(cat "$build/timeout")
xcrun simctl location "$device" start --speed="$speed" --interval=0.5 - < "$build/points"
for ((i=0; i<timeout; i++)); do
  if grep -q ' → 도착$' "$result"; then
    cat "$result"
    if [[ -n "$output" ]]; then
      cp -n "$data/Documents/WalkingDebug.csv" "$output"
      python3 "$here/../Field/analyze.py" "$output" --simulation-speed "$speed"
    fi
    exit 0
  fi
  sleep 1
done
cat "$result"
echo "예상한 순서로 도착하지 못했습니다."
exit 1
