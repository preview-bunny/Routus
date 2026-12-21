#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tests=Tests/RecommendationsFavorites/UI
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

bash Tests/Support/prepare-ui-app.sh "$build"
app="$build/Routus/Routus"
cp Tests/PlaceDetail/{Fixtures,Runner}.swift "$app/"
cp "$tests"/*.swift "$app/"

# 이미 설치된 의존성이 있으면 같은 버전을 재사용한다.
packages=("$HOME"/Library/Developer/Xcode/DerivedData/Routus-*/SourcePackages)
options=(-disableAutomaticPackageResolution)
if [[ -d "${packages[0]}" ]]; then
  options+=(-clonedSourcePackagesDirPath "${packages[0]}" -skipPackageUpdates)
fi
xcodebuild -quiet -project "$build/Routus/Routus.xcodeproj" -scheme Routus \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$build/derived" \
  "${options[@]}" CODE_SIGNING_ALLOWED=NO build

device=$(xcrun simctl create "Routus-Detail-$$" "${DEVICE_TYPE:-iPhone 17}" \
  ${IOS_RUNTIME:+"$IOS_RUNTIME"})
xcrun simctl boot "$device"
bundle="$build/derived/Build/Products/Debug-iphonesimulator/Routus.app"
identifier=$(plutil -extract CFBundleIdentifier raw -o - "$bundle/Info.plist")
xcrun simctl install "$device" "$bundle"
xcrun simctl launch "$device" "$identifier"
report="$(xcrun simctl get_app_container "$device" "$identifier" data)/Documents/detail.txt"
for ((i=0; i<100; i++)); do
  if [[ -f "$report" ]] && grep -q '^DONE' "$report"; then
    cat "$report"
    if [[ -n "${SCREENSHOTS:-}" ]] && compgen -G "$(dirname "$report")/*.png" >/dev/null; then
      mkdir -p "$SCREENSHOTS"
      cp "$(dirname "$report")"/*.png "$SCREENSHOTS/"
    fi
    if grep -q '^FAIL' "$report"; then exit 1; fi
    exit 0
  fi
  sleep 1
done
if [[ -f "$report" ]]; then cat "$report"; fi
echo "상세 검사 시간 초과" >&2
exit 1
