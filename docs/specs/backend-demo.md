# 백엔드 데모 배포와 검증

## 요청이 처리되는 순서

1. iOS 또는 터미널에서 API Gateway의 `POST /places/search`로 요청을 보낸다. API Gateway는 앱이 HTTPS로 호출하는 진입 주소를 제공한다.
2. Lambda가 실행된다. Lambda는 요청이 들어올 때 검색 코드를 실행하는 서비스다. 장소와 행사는 파일을 저장하는 S3에서 읽는다.
3. 조건 검색은 서울 기준 영업시간과 행사 일정, 검색 거리와 예산을 검사한다. 후보가 남으면 기준 좌표의 날씨를 조회하고, 남은 시간을 선택했다면 카카오의 편도 도보 예상 시간과 현장 활동 시간을 합산해 시간 조건을 적용한다.
4. 최종 후보가 있으면 Gemini에 최대 20곳을 전달해 활동과 이유를 붙인다. 후보가 없으면 Gemini 호출을 생략하고 도보 조회 결과에 따라 빈 목록 또는 오류를 반환한다. 검색 규칙과 요청 필드는 [백엔드 작업 스펙](backend-ios-network.md)과 [공통 구현 계약](shared-contract.md#http-요청과-응답)을 참고한다.

## 1. S3 데이터 올리기

업로드 전에 저장소 루트에서 다음 명령으로 장소와 행사 데이터를 검증한다. Python 표준 라이브러리만 사용한다.

```bash
python3 -m backend.validate_demo_data
```

- 장소 ID 중복, 좌표 범위, 행사에 연결된 장소와 날짜, 요일별 영업시간, 행사 관람시간·마지막 입장, 활동 소요시간을 확인한다.
- 성공하면 장소·행사 수가 표시된다. 실패하면 해당 장소 또는 행사 ID와 `activities[0].durationMinutes`처럼 수정할 항목의 경로가 표시된다. 오류를 수정해 명령이 성공하면 업로드한다.

추천 검색어는 장소의 `searchTags` 객체를 사용한다. 키는 `food_pick`(맛집), `date_spot`(데이트), `indoor_activity`(실내 놀거리)이며 값은 선정 근거를 설명하는 문자열이다. 가상 장소의 추가 설정은 시연용으로 기록하고 실제 장소는 확인된 정보에 따라 태그를 붙인다. 태그는 API 응답에 포함하지 않는다.

세 검색어를 배포할 때는 태그가 포함된 `demo/places.json`을 S3에 먼저 올리고 Lambda 코드를 반영한다. 성수역 좌표 `37.544628, 127.055983`과 거리 500m로 `keyword` 요청을 보내면 현재 데이터 기준으로 맛집 18곳, 데이트 98곳, 실내 놀거리 48곳이 나온다. 앱의 추천 버튼과 동일 문구 직접 입력에서 결과의 장소 ID와 순서를 비교한다.
- 따로 내려받은 파일을 확인하려면 `python3 -m backend.validate_demo_data "/경로/places.json"`처럼 파일 경로를 전달한다.
- 요일별 영업시간에서 `[]`는 휴무다. 자정을 넘겨 운영할 수 있으며 `24:00`은 종료 시각에만 쓴다. 확인되지 않은 영업시간과 활동 목록은 생략할 수 있다.

1. AWS 콘솔의 S3에서 기존 데모 버킷을 열고 `demo/` 폴더로 들어간다. 버킷은 파일을 담는 저장 공간이고, 객체 키는 버킷 안에서 파일을 가리키는 이름이다. 퍼블릭 액세스 차단을 켠 상태로 사용한다.
2. 저장소의 [성수·강남 통합 데이터](../../backend/data/places.json)를 업로드한다. 객체 상세에서 키가 `demo/places.json`인지 확인한다.
3. 업로드한 데이터에는 장소를 담은 `places`와 행사 일정을 담은 `events`가 있다. `isMock: true`가 붙은 장소와 행사는 시연용이다. 장소의 `areaId`는 데이터 관리에 쓰고, 검색 범위는 기준 좌표와 거리로 결정한다.

## 2. Lambda 설정과 코드 배포

1. AWS 콘솔에서 기존 검색 Lambda를 열고 **구성 → 권한**에서 실행 역할을 확인한다. 실행 역할은 함수가 AWS 리소스에 접근할 때 사용하는 권한이다. 데모 파일을 읽을 수 있도록 `s3:GetObject`의 리소스를 `arn:aws:s3:::<버킷 이름>/demo/places.json`으로 지정한다.
2. **구성 → 환경 변수**에 아래 값을 설정한다. 환경 변수는 Lambda가 실행될 때 읽는 설정이다. 키의 실제 값은 Lambda 설정 화면에서 입력한다.

   | 이름 | 값 |
   | --- | --- |
   | `PLACES_S3_BUCKET` | 데모 버킷 이름 |
   | `PLACES_S3_KEY` | `demo/places.json`. 생략하면 같은 기본값을 사용한다. |
   | `GEMINI_API_KEY` | Google AI Studio에서 만든 Gemini API 키 |
   | `KAKAO_REST_API_KEY` | 카카오 도보 API를 호출할 수 있는 앱의 REST API 키 |

3. **코드** 탭에서 [Lambda 코드](../../backend/lambda_function.py)를 반영하고 **Deploy**를 누른다. API Gateway의 HTTP API에서 `POST /places/search`가 해당 함수에 연결돼 있는지 확인한다. `$default` 스테이지를 사용하면 호출 주소에 스테이지 이름 없이 `/places/search`를 붙인다.

## 3. 터미널에서 AWS 응답 확인

`routus_demo_endpoint`를 API Gateway의 전체 검색 주소로 바꾼 뒤 저장소 루트에서 실행한다. 성수역을 기준으로 500m 안에 있는 가상 장소를 한 곳씩 검색한다.

```bash
routus_demo_endpoint='https://<API-ID>.execute-api.<REGION>.amazonaws.com/places/search'

routus_time_check() {
  python3 - "$1" "$2" <<'PY' | curl -sS --max-time 28 \
    -w '\nHTTP %{http_code} / %{time_total}s\n' \
    "$routus_demo_endpoint" -H 'Content-Type: application/json' --data-binary @-
import json
import sys

print(json.dumps({
    "mode": "conditions",
    "center": {"latitude": 37.544628, "longitude": 127.055983},
    "keyword": sys.argv[1],
    "filters": {"maxDistanceMeters": 500},
    "recommendationPreferences": {"availableTime": sys.argv[2]},
}))
PY
}

TZ=Asia/Seoul date '+%Y-%m-%d %H:%M:%S %Z'
routus_time_check '온기 커피룸' '30_minutes'
routus_time_check '온기 식탁' '30_minutes'
routus_time_check '온기 식탁' 'one_hour'
```

아래는 두 장소가 영업 중이던 2026년 12월 16일 17:17 KST에 AWS에서 확인한 결과다. 응답 시간은 터미널에서 전체 HTTP 요청에 걸린 시간이며, 재실행할 때는 영업 여부와 외부 API 응답에 따라 달라질 수 있다.

| 장소 | 남은 시간 | HTTP | 결과 | 응답 시간 |
| --- | --- | --- | --- | --- |
| 온기 커피룸 | 30분 | 200 | 추천 1건, 현장 활동 20분 | 6.19초 |
| 온기 식탁 | 30분 | 200 | 0건 | 2.44초 |
| 온기 식탁 | 1시간 | 200 | 추천 1건, 현장 활동 30분 | 3.50초 |

응답의 `recommendation.estimatedDurationSeconds`는 현장 활동 시간이다. 도보 시간은 서버에서 조건을 판정할 때 사용한다.

## 4. CloudWatch에서 요청 확인

Lambda의 **모니터링** 탭에서 CloudWatch 로그를 열고 요청 시각의 로그를 찾는다. CloudWatch는 Lambda가 남긴 실행 기록을 모아 보는 서비스다. 같은 `lambdaRequestID`를 가진 기록을 함께 확인한다.

- `recommendation_context`에서 `localTime`, `weekday`, `isRaining`을 확인한다. 후보가 남아 Gemini 호출로 이어진 조건 검색에서 기록된다.
- `weather_unavailable`은 날씨를 확인하지 못해 나머지 조건으로 검색을 이어간 경우다.
- `gemini_http_response`에서 `finishReason`으로 Gemini가 응답을 끝낸 이유를 확인한다. Lambda는 `STOP`으로 끝났고 모든 후보의 추천이 들어 있는 응답을 사용한다.
- Gemini가 첫 호출에서 HTTP 503을 반환하면 0.5초 기다린 뒤 같은 후보로 한 번만 재시도한다. 두 호출은 최대 12초의 공통 시간 한도를 사용하며 Lambda의 남은 실행 시간에서 응답용 1초를 확보한다. 대기 후 실행 시간이 5초 이상 남는 경우에만 재시도한다.
- `gemini_retry`와 각 Gemini HTTP 로그의 `attempt`로 재시도 결과를 확인한다. 시간이 부족해 재시도하지 못하면 `gemini_retry_skipped`가 기록된다.
- 첫 호출과 재시도가 모두 `503`이면 `recommendation_fallback`이 기록된다. 조건을 통과한 장소는 `200`으로 반환하며 `recommendationStatus`는 `unavailable`이다. 앱에서 추천 안내와 함께 장소 목록이 표시되고, 장소를 선택하면 일반 상세가 열린다.
- `completed`의 `placeCount`는 추천을 붙인 장소 수다. S3나 추천 처리 중 오류가 발생하면 [API 오류 코드](shared-contract.md#http-요청과-응답)를 함께 확인한다.

### 성수역 30분 조건 검색의 단계별 로그 확인

키워드 없이 성수역 반경 500m를 검색한다. 데모 장소가 영업 중일 때 실행하면 도보 조회와 Gemini 로그를 함께 확인하기 쉽다.

```bash
curl -sS --max-time 28 -w '\nHTTP %{http_code} / %{time_total}s\n' \
  "$routus_demo_endpoint" -H 'Content-Type: application/json' \
  --data-raw '{"mode":"conditions","center":{"latitude":37.544628,"longitude":127.055983},"filters":{"maxDistanceMeters":500},"recommendationPreferences":{"availableTime":"30_minutes"}}'
```

CloudWatch에서 같은 `lambdaRequestID`의 `search_stage` 로그를 찾는다. `elapsedMs`는 서버가 해당 단계를 처리하는 데 걸린 밀리초다. 호출하지 않은 단계는 기록되지 않는다.

| 단계 | 후보 수 읽는 법 |
| --- | --- |
| `s3` | `candidateCountOut`은 S3에서 읽어 검증한 장소 수다. 이 시점의 입력 후보 수는 정해져 있지 않다. |
| `weather` | 입력과 출력 후보 수는 같다. `unavailable`이면 날씨 확인에 실패해 나머지 조건으로 계속 검색했다는 뜻이다. |
| `kakao_walking` | 입력은 도보 조회 전 후보 수, 출력은 도보·활동 시간 조건을 통과한 수다. `kakaoRequestCount`는 실제 카카오 호출 수(성공·실패 포함), `routeCacheHitCount`는 저장한 도보 시간을 재사용한 수다. `routeResolvedCount`는 신규 조회와 재사용으로 도보 시간을 확인한 수다. `sameLocationCount`는 출발점과 장소가 같아 도보 시간이 0초인 경우, `routeFailedCount`는 조회에 실패한 수다. `overTimeCount`는 시간 초과, `notEvaluatedCount`는 조회 한도나 시간 예산 등으로 평가를 건너뛴 수다. |
| `gemini` | 입력은 Gemini에 보낸 후보 수, 출력은 검증을 통과한 추천 수다. 실패 시 상태와 기존 종료 사유 로그를 함께 확인한다. |

추천 입력 변경 전후를 비교할 때는 위 요청을 같은 조건으로 순차 실행한다. `gemini` 단계에서 입력과 출력이 모두 20곳이고 상태가 `ok`인 요청끼리 `elapsedMs`를 비교한다. Gemini 응답 로그의 `attempt`와 Lambda `REPORT`의 `Init Duration`도 확인하면 재시도나 새 실행 환경의 영향을 구분할 수 있다. 추천 이유는 한 문장, 40자 이내를 요청하며 출력 토큰 한도는 4,096을 사용한다.

도보 시간 재사용은 위 요청을 5분 안에 여러 번 순차 실행해서 확인한다. CloudWatch **Logs Insights**에서 Lambda 로그 그룹을 선택한 뒤 아래 쿼리를 실행한다.

```text
fields @timestamp, @logStream, lambdaRequestID, elapsedMs, candidateCountOut,
       kakaoRequestCount, routeCacheHitCount, routeFailedCount
| filter result = "search_stage" and stage = "kakao_walking"
| sort @timestamp asc
```

같은 `@logStream`의 요청끼리 `kakaoRequestCount`와 `elapsedMs`가 줄고 `routeCacheHitCount`가 늘어나는지 확인한다. 영업시간과 날씨 조건이 같다면 `candidateCountOut`과 응답의 장소 ID도 비교한다. 도보 시간은 성공한 응답을 받은 시점부터 5분간 같은 Lambda 실행 환경의 메모리에 저장한다. 새 실행 환경이나 만료된 경로는 다시 조회하므로 호출이 발생할 수 있다.

통과한 장소가 0곳이면 `empty_result`의 `httpStatus`와 `emptyReason`, 도보 단계의 후보 수를 확인한다.

- `no_matching_places`는 기본 검색·필터에 맞는 장소가 없었음을 뜻한다. `no_time_eligible_activities`는 도보 조회 전에 확인 가능한 소요시간을 가진 활동이 없거나 활동 시간만으로도 상한을 넘었음을 뜻한다.
- `no_places_within_available_time`은 도보 시간까지 확인한 후보가 모두 선택한 시간을 넘었음을 뜻한다.
- `walking_lookup_failed`는 도보 조회 실패가 있었고 확인된 도보 시간이 하나도 없었음을 뜻한다. 일부 조회만 실패했거나 평가하지 못한 후보가 남은 상태에서 결과가 0건이면 `walking_lookup_incomplete`로 기록한다.
- `routeFailedCount`가 0보다 크고 통과한 장소가 없으면 HTTP 503과 `walking_route_unavailable`을 반환한다. 조회 실패 없이 `notEvaluatedCount`만 0보다 크면 HTTP 200의 빈 목록에 `searchStatus: "walking_evaluation_incomplete"`를 붙인다.

## 5. iOS 시뮬레이터에서 확인

1. Xcode에서 **Product → Scheme → Edit Scheme → Run → Arguments**를 연다. **Environment Variables**의 `ROUTUS_PLACE_SEARCH_ENDPOINT`에 API Gateway의 전체 HTTPS `/places/search` 주소를 넣는다.
2. 시뮬레이터에서 앱을 실행하고 **지역 직접 선택**에서 성수역을 선택한다. **AI 추천**에서 남은 시간과 활동 종류를 고르고 결과 목록과 추천 상세를 확인한다.
3. 조건에 맞는 장소가 0건이면 **조건에 맞는 장소가 없어요**와 **조건 수정**을 표시한다. 도보 조회에 실패해 결과가 없으면 **도보 시간을 확인하지 못했어요**와 **다시 시도**를 표시한다. 조회 오류 없이 한도나 시간 제한 때문에 미평가 후보가 남으면 **확인한 장소 중에는 조건에 맞는 곳이 없어요**와 **조건 수정**을 표시한다.

## 6. AWS 없이 백엔드 자동 테스트 실행

저장소 루트에서 실행한다. 가상 환경은 테스트에 필요한 파이썬 패키지를 프로젝트 바깥에 설치하는 공간이다. `boto3` 설치가 끝나면 테스트는 고정된 서울 시각과 S3·날씨·Gemini·도보 응답을 사용한다.

```bash
routus_test_env="$(mktemp -d /tmp/routus-backend-tests.XXXXXX)"
python3 -m venv "$routus_test_env"
"$routus_test_env/bin/python" -m pip install boto3
PYTHONDONTWRITEBYTECODE=1 "$routus_test_env/bin/python" -m unittest discover -s backend/tests -v
```

테스트는 행사 기간과 입장 마감, 장소 영업시간, 비 올 때 실내 우선, 날씨 조회 실패, 후보 0건, 도보와 활동의 합산, 활동 대안 유지, 도보 조회 상한을 검증한다.
