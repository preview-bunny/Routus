#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build="${1:?화면 테스트용 임시 디렉터리가 필요합니다.}"

# 개인 서명과 기기 설정은 복사하지 않는다. 앱의 실제 화면과 서비스는 작업 트리에서 읽는다.
app="$build/Routus/Routus"
mkdir -p "$app"
git archive HEAD Routus/Routus.xcodeproj Routus/Routus/Info.plist | tar -x -C "$build"
# 작업 트리에서 이동한 파일도 포함하고, 테스트용 SceneDelegate만 컴파일한다.
git ls-files -z --cached --others --exclude-standard -- docs/specs/recommendation-cases.json \
  Routus/Routus/{App,Features,Shared,Services,Resources,Routus.xcdatamodeld} \
  ':(exclude)Routus/Routus/App/SceneDelegate.swift' |
  while IFS= read -r -d '' file; do
    if [[ -f "$file" ]]; then
      printf '%s\0' "$file"
    fi
  done | tar -cf - --null -T - | tar -x -C "$build"

cp Tests/Support/ResultBannerChecks.swift "$app/"
