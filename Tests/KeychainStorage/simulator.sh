#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build=$(mktemp -d)
device=""
cleanup() {
  if [[ -n "$device" ]]; then
    xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
    xcrun simctl delete "$device" || true
  fi
  rm -rf "$build"
}
trap cleanup EXIT

# 별도 앱에 저장소와 테스트 코드만 포함해 개발자의 기기와 앱 데이터를 격리한다.
app="$build/StorageChecks.app"
identifier=com.routus.tests.StorageChecks
mkdir "$app"
cat > "$app/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleExecutable</key><string>StorageChecks</string>
<key>CFBundleName</key><string>StorageChecks</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict/>
</dict>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
# 시뮬레이터에서 기본 Keychain 접근 그룹을 결정할 테스트 앱 식별자만 지정한다.
cat > "$build/Simulator.plist" <<PLIST
<plist version="1.0"><dict>
<key>application-identifier</key><string>TESTROUTUS.$identifier</string>
</dict></plist>
PLIST
xcrun --sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios26.0-simulator" \
  -swift-version 6 -default-isolation MainActor -module-cache-path "$build/cache" \
  Routus/Routus/Services/Persistence/KeychainStore.swift Tests/KeychainStorage/SimulatorApp.swift \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$build/Simulator.plist" \
  -o "$app/StorageChecks"
codesign --force --sign - "$app"
device=$(xcrun simctl create "Routus-Storage-$$" "${DEVICE_TYPE:-iPhone 17}" ${IOS_RUNTIME:+"$IOS_RUNTIME"})
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
report="$(xcrun simctl get_app_container "$device" "$identifier" data)/Documents/result.txt"

for phase in write read; do
  xcrun simctl launch "$device" "$identifier" "$phase"
  for ((i=0; i<45; i++)); do
    if [[ -f "$report" ]]; then break; fi
    sleep 1
  done
  if [[ ! -f "$report" ]]; then echo "FAIL $phase 응답 시간 초과"; exit 1; fi
  if ! grep -qx PASS "$report"; then cat "$report"; exit 1; fi
  echo "PASS $phase"
  xcrun simctl terminate "$device" "$identifier"
  rm "$report"
done
