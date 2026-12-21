# 백엔드 데모 배포와 검증

[발표 목표](backend-ios-network.md) · [요청·응답 계약](shared-contract.md#http-요청과-응답) · [통합 검증](integration.md)

기존 환경을 유지하며 서버에서 이전 요청과 신규 요청을 함께 검증한 뒤 앱을 전환한다. 아래 배포 절차와 목표 응답은 실제 배포 완료 기록과 구분한다.

## 요청이 처리되는 순서

1. iOS 또는 터미널에서 API Gateway의 `POST /places/search`로 요청을 보낸다. API Gateway는 앱이 HTTPS로 호출하는 진입 주소를 제공한다.
2. Lambda가 실행된다. Lambda는 요청이 들어올 때 검색 코드를 실행하는 서비스다. 장소와 행사는 파일을 저장하는 S3에서 읽는다.
3. 신규 조건 추천은 원본 가상 장소 330곳에 포함·제외 목록과 가격·거리·영업·활동을 적용한다. 보정 도보 시간과 사용자 선택을 바탕으로 우선 12곳의 경로를 검사한다. 통과한 장소가 12곳 미만이면 6곳씩 최대 24곳까지 확인한다. 도착·종료와 마감을 초 단위로 판정한다.
4. 가능한 활동을 가진 최대 20곳에서 Gemini가 장소당 하나씩 최대 10곳을 고른다. 후보가 없으면 AI 호출을 생략한다. 생성 실패 시 검증 활동을 유지하고 이유만 생략한다.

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
   | `KAKAO_REST_API_KEY` | 지역·주소 조회와 도보·자전거·자동차·대중교통 경로 조회용 REST API 키. Lambda에만 설정한다. |
   | `RECOMMENDATION_DETAIL_SIGNING_KEY` | 상세 요약 전용 비밀값. 기존 검색만 사용할 때는 생략할 수 있다. |

   상세 요약을 사용하려면 별도로 생성한 무작위 값 하나를 Lambda에 설정한다. 예를 들어 로컬 터미널에서 `python3 -c 'import secrets; print(secrets.token_hex(32))'`를 한 번 실행하고 출력된 64자리 값을 사용한다. 이 값을 앱, Git, PR, 캡처, 채팅에 남기지 않는다. 키를 교체하면 이전 검색의 요약은 검증할 수 없으므로 새로 검색한다.

3. **코드** 탭에서 [Lambda 코드](../../backend/lambda_function.py)를 반영하고 **Deploy**를 누른다. API Gateway의 HTTP API에서 `POST /places/search`가 해당 함수에 연결돼 있는지 확인한다. `$default` 스테이지를 사용하면 호출 주소에 스테이지 이름 없이 `/places/search`를 붙인다.

### 앱과 서버의 카카오 키 구분

- iOS는 [개인 스킴에 개발자 토큰을 등록](ios-map-configuration.md)하고 별도 지도 설정 API와 Keychain으로 SDK 키를 가져온다. 카카오 키는 앱 소스나 스킴에 넣지 않는다.
- Lambda는 카카오 REST 요청을 보낼 때 환경 변수의 키를 사용한다. 앱에서 REST 키를 제거해도 Lambda 설정과 API Gateway 경로는 유지한다. 앱 변경만으로는 서버를 재배포할 필요가 없다.
- 앱에서 선언을 삭제해도 이전 Git 기록이나 기존 앱 빌드의 키는 사라지지 않는다. 기존 키의 교체는 별도 작업이다. 교체 시 Lambda에 새 값을 적용하고 지역 검색, 주소 조회, 네 이동 수단과 추천 도보 조회를 검증한 뒤 기존 키 사용처를 확인한다.

### 지역 검색과 좌표 주소 조회 배포 및 검증

1. 기존 Lambda의 `KAKAO_REST_API_KEY`가 카카오 로컬 API에도 사용 가능한지 확인한다. 앱에 키를 추가할 필요는 없다.
2. 최신 Lambda 코드를 배포한 뒤 기존 HTTP API의 **Routes**에 `POST /regions/search`와 `POST /locations/address`를 추가한다. 두 경로 모두 기존 장소 검색 Lambda에 연결한다. 자동 배포가 꺼져 있으면 앱이 사용하는 스테이지에 배포한다.
3. 아래 기본 주소는 기존 검색 URL에서 `/places/search`를 뺀 값이다. 별도 스테이지 이름이 있다면 주소 끝에 유지한다. 각 명령은 실제 카카오 API 사용량에 포함된다.

```bash
routus_base='https://7hdugz4nfe.execute-api.ap-southeast-2.amazonaws.com'
routus_lookup() {
  curl -sS --max-time 15 -w '\nHTTP %{http_code}\n' \
    -H 'Content-Type: application/json' --data-raw "$2" "$routus_base/$1"
}

routus_lookup regions/search '{"query":"성수역"}'
routus_lookup regions/search '{"query":"강남역"}'
routus_lookup regions/search '{"query":"서울 성동구 성수동2가","mode":"exact"}'
routus_lookup locations/address '{"latitude":37.54444,"longitude":127.05611,"kind":"region"}'
routus_lookup locations/address '{"latitude":37.54444,"longitude":127.05611,"kind":"street"}'
routus_lookup locations/address '{"latitude":91,"longitude":127,"kind":"region"}'
```

4. 역 검색에서 `regions`의 역 우선 순서와 좌표를 확인한다. 정확 일치 검색은 `center`와 `hasSpecificAddress`를 반환한다. 좌표 조회는 `address`를 반환하며 주소가 없는 지점은 null일 수 있다. 마지막 잘못된 위도 요청은 HTTP 400을 기대한다. [응답 및 오류 기준](shared-contract.md#지역-검색과-좌표-주소-조회)을 참고한다.
5. 시뮬레이터에서 성수역 GPX를 적용하고 지역 직접 선택으로 강남역을 찾는다. 강남역 선택 후 장소 검색 기준이 바뀌는지, 내 위치로 복귀하는지 확인한다. 위치 권한을 거부한 상태에서도 지역 직접 선택을 확인한다.
6. 길찾기의 현재 위치와 선택한 장소의 주소를 확인한다. 주소 보완 실패 시 기존 선택 좌표가 바뀌지 않아야 한다. 일반 상세 미니 지도는 유효한 좌표가 있으면 주소 조회를 생략한다. 지도 배경은 앱의 지도 SDK가 표시하므로 별도 AWS 이미지 경로나 배포가 필요 없다.
7. 로컬 검사는 저장소 루트에서 백엔드 테스트 환경으로 `python3 -m unittest backend.tests.test_local_lookup -v`, Mac에서 `bash Tests/WalkingGuidance/run.sh`를 실행한다. 두 검사 모두 모의 응답을 사용한다.

### 도보와 자전거 경로 배포 및 검증

1. Lambda의 기존 `KAKAO_REST_API_KEY`에 도보와 자전거 길찾기 사용 권한이 있는지 확인한다. 앱에 별도 인증 헤더를 추가하지 않는다.
2. 기존 검색 Lambda에 최신 `backend/lambda_function.py`를 반영해 배포한다. API Gateway의 같은 HTTP API에서 **Routes → Create**로 `POST /routes/search`를 추가하고 해당 Lambda를 연결한다. 자동 배포가 꺼져 있으면 사용 중인 스테이지에 배포한다.
3. 위 지역 검색 절의 `routus_base`와 `routus_lookup`을 먼저 정의한다. 아래는 성수역에서 뚝섬역까지 실제 경로를 조회한다. 정상 요청 두 건은 외부 API 사용량에 포함된다.

```bash
routus_lookup routes/search '{"mode":"walking","origin":{"latitude":37.54444,"longitude":127.05611},"destination":{"latitude":37.54724,"longitude":127.04739}}'
routus_lookup routes/search '{"mode":"bicycle","origin":{"latitude":37.54444,"longitude":127.05611},"destination":{"latitude":37.54724,"longitude":127.04739}}'
routus_lookup routes/search '{"mode":"walking","origin":{"latitude":91,"longitude":127},"destination":{"latitude":37,"longitude":127}}'
```

4. 앞 두 응답은 HTTP 200, `routes` 한 건과 요청한 이동 수단을 확인한다. [좌표와 안내 순번 규칙](shared-contract.md#이동-수단별-경로-조회)에 맞는지 확인한다. 마지막 요청은 외부 호출 없이 HTTP 400과 `invalid_request`가 나와야 한다.
5. 시뮬레이터에서 출발지를 성수역으로 지정한 뒤 장소 상세의 길찾기를 연다. 도보와 자전거 미리보기에서 경로선·거리·시간이 바뀌는지, 도보 안내 시작과 종료, 네트워크 복구 후 재시도가 기존대로 동작하는지 확인한다.
6. 로컬에서는 백엔드 테스트 환경에서 `python3 -m unittest backend.tests.test_routes -v`와 Mac의 `bash Tests/WalkingGuidance/run.sh`를 저장소 루트에서 실행한다. 두 검사는 같은 예시 응답을 사용하고 외부 API에 요청하지 않는다.

### 자동차 경로 배포 및 검증

1. 기존 `KAKAO_REST_API_KEY`로 카카오모빌리티 자동차 길찾기를 사용할 수 있는지 확인한다. Lambda에 최신 `backend/lambda_function.py`를 배포한다. 도보·자전거용 `POST /routes/search`가 이미 연결되어 있으면 API Gateway 경로를 추가할 필요가 없다. S3 데이터도 그대로 사용한다.
2. 위 지역 검색 절에서 정의한 `routus_lookup`으로 성수역에서 뚝섬역까지 조회한다. 첫 요청은 실제 외부 API를 호출한다.

```bash
routus_lookup routes/search '{"mode":"driving","origin":{"latitude":37.54444,"longitude":127.05611},"destination":{"latitude":37.54724,"longitude":127.04739}}'
routus_lookup routes/search '{"mode":"driving","origin":{"latitude":37.54444,"longitude":127.05611},"destination":{"latitude":37.54444,"longitude":127.05611}}'
routus_lookup routes/search '{"mode":"invalid","origin":{"latitude":37.54444,"longitude":127.05611},"destination":{"latitude":37.54724,"longitude":127.04739}}'
```

3. 첫 응답은 HTTP 200과 자동차 경로 한 건, 양수 거리, 예상 초, 두 점 이상의 경로선과 [자동차 안내 및 요금](shared-contract.md#자동차-미리보기)을 확인한다. 동일 위치는 422 `no_route`, 미지원 이동 수단은 400 `invalid_request`여야 한다. 정상 입력에서 503이면 인증과 서비스 사용 권한을 확인한다.
4. 위 도보·자전거 요청도 다시 실행한다. 시뮬레이터에서 자동차 미리보기의 우회 경로, 거리·시간, 상세 요금과 구간별 안내를 확인한다. 네트워크 복구 후 같은 두 지점으로 재시도하고 도보 전환과 종료도 확인한다.
5. 로컬에서는 백엔드 테스트 환경에서 `python3 -m unittest backend.tests.test_routes -v`와 `bash Tests/WalkingGuidance/run.sh`로 검증한다. 모의 응답 검사와 실제 AWS 배포 결과는 구분해 기록한다.

### 대중교통 경로 배포 및 검증

1. Lambda의 기존 카카오 REST 키로 대중교통 길찾기를 사용할 수 있는지 확인한다. 최신 `backend/lambda_function.py`를 배포한다. 기존 `POST /routes/search`를 사용하며 새 API Gateway 경로나 S3 변경은 없다.
2. 위에서 정의한 함수로 성수역에서 강남역까지 조회하고 동일 지점과 잘못된 위도도 확인한다.

```bash
routus_lookup routes/search '{"mode":"transit","origin":{"latitude":37.54444,"longitude":127.05611},"destination":{"latitude":37.49795,"longitude":127.02762}}'
routus_lookup routes/search '{"mode":"transit","origin":{"latitude":37.54444,"longitude":127.05611},"destination":{"latitude":37.54444,"longitude":127.05611}}'
routus_lookup routes/search '{"mode":"transit","origin":{"latitude":91,"longitude":127},"destination":{"latitude":37.49795,"longitude":127.02762}}'
```

3. 정상 탐색 시 HTTP 200과 [후보별 좌표·환승·요금](shared-contract.md#대중교통-미리보기)을 확인한다. 실제 후보 수와 노선은 조회 시각에 따라 달라진다. 동일 지점은 422 `no_route`, 잘못된 위도는 400 `invalid_request`다.
4. 시뮬레이터에서 탭과 후보를 바꾸며 노선, 환승 도보, 요금과 지도 경로가 일치하는지 확인한다. 같은 결과에서 후보를 바꿔도 추가 요청이 없어야 한다. 네트워크 복구 후 재시도와 도보 전환도 확인한다.
5. 일부 후보 오류는 로컬에서 `python3 -m unittest backend.tests.test_routes.TransitTests -v`와 `bash Tests/WalkingGuidance/run.sh`로 재현한다. 실제 AWS 응답과 구분해 기록한다.

## 3. 터미널에서 AWS 응답 확인

### 신규 조건 요청 확인

서버에 신규 분기가 반영된 뒤 저장소 루트에서 실행한다. 아래 주소는 실제 데모 주소로 바꾼다. 고정 예시의 마감을 현재 서울 시각 기준으로 바꾸고 일반 추천을 확인한다. 저장한 장소 한 곳만 확인할 때는 `includedPlaceIDs`를 제거하는 줄을 뺀다.

```bash
routus_demo_endpoint='https://<API-ID>.execute-api.<REGION>.amazonaws.com/places/search'
python3 - <<'PYREQUEST' | curl -sS --max-time 28 -w '\nHTTP %{http_code} / %{time_total}s\n' "$routus_demo_endpoint" -H 'Content-Type: application/json' --data-binary @-
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo
import json

payload = json.loads(Path('docs/specs/recommendation-cases.json').read_text())['savedRequest']
prefs = payload['recommendationPreferences']
prefs.pop('includedPlaceIDs')
prefs.pop('preferredActivityTypes')
now = datetime.now(ZoneInfo('Asia/Seoul')).replace(microsecond=0)
prefs['deadline'] = (now + timedelta(minutes=prefs['availableMinutes'])).isoformat()
print(json.dumps(payload))
PYREQUEST
```

현재 시간과 경로에 따라 건수가 달라진다. 응답의 각 활동에서 도보 + 현장 = 총 초, 마감·입장 한도, 비용과 순위, 장소 중복 여부를 확인한다. 강제 실패와 고정 사례는 서버 호출 없이 [공통 응답 10종](integration.md#공통-응답-사례)으로 대조한다.

### 이전 요청 호환과 과거 실측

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
- 신규 요청은 Gemini가 보낸 모든 항목의 조합·순서·중복을 검사하고 유효한 최대 10건만 남긴다. 모델에 보낸 전체 후보 수와 같을 필요는 없다.
- 최종 AI 추천이 1~4곳이면 CloudWatch의 `ranking_supplement`에서 재검사 통과 장소 수(`validPlaceCount`), 유효한 AI 추천 수(`modelCount`), 서버가 보충한 수(`supplementedCount`)를 확인한다. 뒤 두 값의 합은 유효 장소 수와 5 중 작은 값이다. 예를 들어 검증 12곳에서 카페 3곳만 선정되면 2곳을 보충한다. 추가 도보·Gemini 호출 없이 첫 3곳의 카테고리를 조정한 뒤 목록과 상세 요약 순위를 일치시킨다.
- Gemini가 첫 호출에서 HTTP 503을 반환하면 0.5초 기다린 뒤 같은 후보로 한 번만 재시도한다. 두 호출은 최대 12초의 공통 시간 한도를 사용하며 Lambda의 남은 실행 시간에서 응답용 1초를 확보한다. 대기 후 실행 시간이 5초 이상 남는 경우에만 재시도한다.
- `gemini_retry`와 각 Gemini HTTP 로그의 `attempt`로 재시도 결과를 확인한다. 시간이 부족해 재시도하지 못하면 `gemini_retry_skipped`가 기록된다.
- 기존 요청에서 두 번의 503 이후 일반 장소만 표시하던 결과를 회귀 검사한다. 신규 요청의 생성 실패는 `recommendationStatus = unavailable`과 수치가 담긴 추천 객체로 표시한다. `reason`만 생략한다.
- `completed`의 `placeCount`는 추천을 붙인 장소 수다. S3나 추천 처리 중 오류가 발생하면 [API 오류 코드](shared-contract.md#http-요청과-응답)를 함께 확인한다.

### 성수역 30분 조건 검색의 단계별 로그 확인

아래는 **이전 요청**의 비교 명령이다. 신규 단계는 위의 신규 요청을 사용한다.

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

신규 요청은 같은 조건과 실행 환경끼리 단계별 `elapsedMs`를 비교한다. 도보 단계의 `targetCount`(목표 12곳), `targetReached`(목표 달성), `categoryCount`(통과 카테고리 수)를 확인한다. `kakaoRequestCount`는 실제 호출 수, `routeCacheHitCount`는 재사용 수다. 12곳을 확보하면 `notEvaluatedCount`가 남아도 정상 종료한다. 검증된 장소 최대 20곳과 실제 응답 최대 10곳을 별도 기록한다. `attempt`, `Init Duration`으로 재시도와 새 실행 환경을 구분한다.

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

### 상세 추천 요약 확인 · PR 6 배포 후

1. 분 단위 조건 검색에서 장소가 한 곳 이상 나오는 조건을 사용한다. 정상 추천과 조건 기준 대체 추천 모두 최상위 `detailContext` 안에 `summary`와 `signature`가 있어야 한다. 기존 `places` 순서는 그대로 유지된다.
2. 응답 본문은 공유하지 않고 아래 명령으로 두 값의 존재 여부만 확인한다. `curl`로 저장한 JSON 본문 파일의 경로를 `<` 뒤에 지정한다.

   ```bash
   python3 -c 'import json,sys; r=json.load(sys.stdin); c=r.get("detailContext") or {}; print("장소 수",len(r["places"]),"요약",bool(c.get("summary")),"서명",bool(c.get("signature")))' < /tmp/routus-search.json
   ```

3. 0건, 키워드·주변 검색, 이전 시간 구간 요청은 요약을 발급하지 않는다. 키가 없거나 앞뒤 공백을 제거한 값이 32바이트 미만인 경우에도 목록은 정상 반환한다.
4. 이 단계는 목록 발급과 서버 내부 검증까지만 포함한다. 상세 요청 경로와 실제 설명 생성은 PR 7에서 연결한다.

## 5. iOS 시뮬레이터에서 확인

1. 기존 카카오 지도 설정을 유지하고 Xcode에서 Routus를 실행한다. 검색 주소는 [앱 공통 설정](backend-ios-network.md#앱-공통-검색-서버)을 사용한다. 이전 Scheme의 `ROUTUS_PLACE_SEARCH_ENDPOINT`는 앱이 읽지 않으므로 비활성화해도 된다.
2. 지역 직접 선택에서 강남역을 선택하고 ‘카페’와 ‘가까운 곳’을 각각 확인한다. Xcode 디버거에서 장소 검색 요청이 모두 같은 AWS 서버의 `POST /places/search`로 전송되는지 확인한다. 검색 결과가 없을 때는 카카오 장소를 섞지 않는다.
3. 직접 선택에서 성수역을 지정하고 30분·5천 원으로 제출한다. 목록과 마커·상세의 시간·금액·활동 ID가 일치해야 한다. 더보기에서 신규 호출이 없어야 한다.
4. 상세 설명을 지원하는 추천 결과가 있으면 해당 장소를 연다. 상세 요청 시 검색과 같은 서버의 `POST /recommendations/detail`로 전송되는지 확인한다.
5. 정상 0건과 미완료 0건, 경로 실패, AI 실패와 일부 미확인 중첩을 구분한다. 마감이 지나면 재시도 대신 시간 재설정을 연다. 실기기 권한·예약·완료 검증은 [통합 검증표](integration.md#통합-검증표)를 사용한다.

## 6. AWS 없이 백엔드 자동 테스트 실행

저장소 루트에서 실행한다. 가상 환경은 테스트에 필요한 파이썬 패키지를 프로젝트 바깥에 설치하는 공간이다. `boto3` 설치가 끝나면 테스트는 고정된 서울 시각과 S3·날씨·Gemini·도보 응답을 사용한다.

```bash
routus_test_env="$(mktemp -d /tmp/routus-backend-tests.XXXXXX)"
python3 -m venv "$routus_test_env"
"$routus_test_env/bin/python" -m pip install boto3
PYTHONDONTWRITEBYTECODE=1 "$routus_test_env/bin/python" -m unittest discover -s backend/tests -v
```

테스트는 행사 기간과 입장 마감, 장소 영업시간, 비 올 때 실내 우선, 날씨 조회 실패, 후보 0건, 도보와 활동의 합산, 활동 대안 유지, 도보 조회 상한을 검증한다.

기존 테스트 통과만으로 신규 계약이 검증되지는 않는다. 서버 테스트에 신규 필드·시간 경계·포함과 제외 우선순위·부분 성공·생성 실패·기존 형식 호환 사례를 추가하고 실행 결과를 별도로 남긴다.
