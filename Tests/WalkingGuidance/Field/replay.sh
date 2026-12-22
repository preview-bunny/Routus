#!/bin/bash
set -euo pipefail

# 기존 파일과 섞이지 않도록 실행마다 별도 폴더를 사용한다.
here="$(cd "$(dirname "$0")" && pwd)"
ROUTUS_ROUTE_SAMPLES="$(cd "${1:?저장된 카카오 응답 폴더를 지정하세요.}" && pwd)"
export ROUTUS_ROUTE_SAMPLES
[[ -f "$ROUTUS_ROUTE_SAMPLES/places.json" ]] || { echo "places.json 누락"; exit 1; }
output="${2:?새 출력 폴더를 지정하세요.}"
mkdir "$output"
ROUTUS_REPLAY_OUTPUT="$(cd "$output" && pwd)"
export ROUTUS_REPLAY_OUTPUT
bash "$here/../run.sh"
python3 -B "$here/summarize.py" "$ROUTUS_ROUTE_SAMPLES" "$ROUTUS_REPLAY_OUTPUT"
