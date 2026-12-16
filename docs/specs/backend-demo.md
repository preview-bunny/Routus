# 백엔드 데모 배포와 검증

## 요청이 처리되는 순서

1. iOS 또는 터미널에서 API Gateway의 `POST /places/search`로 요청을 보낸다. API Gateway는 앱이 HTTPS로 호출하는 진입 주소를 제공한다.
2. Lambda가 실행된다. Lambda는 요청이 들어올 때 검색 코드를 실행하는 서비스다. 장소와 행사는 파일을 저장하는 S3에서 읽는다.
3. 조건 검색은 서울 기준 영업시간과 행사 일정, 검색 거리와 예산을 검사한다. 후보가 남으면 기준 좌표의 날씨를 조회하고, 남은 시간을 선택했다면 카카오의 편도 도보 예상 시간과 현장 활동 시간을 합산해 시간 조건을 적용한다.
4. 최종 후보가 있으면 Gemini에 최대 20곳을 전달해 활동과 이유를 붙인다. 후보가 없으면 `HTTP 200`과 `{"places":[]}`를 반환한다. 검색 규칙과 요청 필드는 [백엔드 작업 스펙](backend-ios-network.md)과 [공통 구현 계약](shared-contract.md#http-요청과-응답)을 참고한다.

## 1. S3 데이터 올리기

업로드 전에 저장소 루트에서 다음 명령으로 장소와 행사 데이터를 검증한다. Python 표준 라이브러리만 사용한다.

```bash
python3 -m backend.validate_demo_data
```

- 장소 ID 중복, 좌표 범위, 행사에 연결된 장소와 날짜, 요일별 영업시간, 행사 관람시간·마지막 입장, 활동 소요시간을 확인한다.
- 성공하면 장소·행사 수가 표시된다. 실패하면 해당 장소 또는 행사 ID와 `activities[0].durationMinutes`처럼 수정할 항목의 경로가 표시된다. 오류를 수정해 명령이 성공하면 업로드한다.
- 따로 내려받은 파일을 확인하려면 `python3 -m backend.validate_demo_data "/경로/seongsu.json"`처럼 파일 경로를 전달한다.
- 요일별 영업시간에서 `[]`는 휴무다. 자정을 넘겨 운영할 수 있으며 `24:00`은 종료 시각에만 쓴다. 확인되지 않은 영업시간과 활동 목록은 생략할 수 있다.

1. AWS 콘솔의 S3에서 기존 데모 버킷을 열고 `demo/` 폴더로 들어간다. 버킷은 파일을 담는 저장 공간이고, 객체 키는 버킷 안에서 파일을 가리키는 이름이다. 퍼블릭 액세스 차단을 켠 상태로 사용한다.
2. 저장소의 [성수동 데이터](../../backend/data/seongsu.json)를 업로드한다. 객체 상세에서 키가 `demo/seongsu.json`인지 확인한다.
3. 업로드한 데이터에는 장소를 담은 `places`와 행사 일정을 담은 `events`가 있다. `[가상]`으로 표시된 장소와 해당 장소의 활동 소요시간은 시연용이다.

## 2. Lambda 설정과 코드 배포

1. AWS 콘솔에서 기존 검색 Lambda를 열고 **구성 → 권한**에서 실행 역할을 확인한다. 실행 역할은 함수가 AWS 리소스에 접근할 때 사용하는 권한이다. 데모 파일을 읽을 수 있도록 `s3:GetObject`의 리소스를 `arn:aws:s3:::<버킷 이름>/demo/seongsu.json`으로 지정한다.
2. **구성 → 환경 변수**에 아래 값을 설정한다. 환경 변수는 Lambda가 실행될 때 읽는 설정이다. 키의 실제 값은 Lambda 설정 화면에서 입력한다.

   | 이름 | 값 |
   | --- | --- |
   | `PLACES_S3_BUCKET` | 데모 버킷 이름 |
   | `PLACES_S3_KEY` | `demo/seongsu.json`. 생략하면 같은 기본값을 사용한다. |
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
- `completed`의 `placeCount`는 추천을 붙인 장소 수다. S3나 추천 처리 중 오류가 발생하면 [API 오류 코드](shared-contract.md#http-요청과-응답)를 함께 확인한다.

## 5. iOS 시뮬레이터에서 확인

1. Xcode에서 **Product → Scheme → Edit Scheme → Run → Arguments**를 연다. **Environment Variables**의 `ROUTUS_PLACE_SEARCH_ENDPOINT`에 API Gateway의 전체 HTTPS `/places/search` 주소를 넣는다.
2. 시뮬레이터에서 앱을 실행하고 **지역 직접 선택**에서 성수역을 선택한다. **AI 추천**에서 남은 시간과 활동 종류를 고르고 결과 목록과 추천 상세를 확인한다.
3. 결과가 없으면 **조건에 맞는 장소가 없어요**가 표시되고 **조건 수정**을 통해 기존 선택값을 다시 조정할 수 있다.

## 6. AWS 없이 백엔드 자동 테스트 실행

저장소 루트에서 실행한다. 가상 환경은 테스트에 필요한 파이썬 패키지를 프로젝트 바깥에 설치하는 공간이다. `boto3` 설치가 끝나면 테스트는 고정된 서울 시각과 S3·날씨·Gemini·도보 응답을 사용한다.

```bash
routus_test_env="$(mktemp -d /tmp/routus-backend-tests.XXXXXX)"
python3 -m venv "$routus_test_env"
"$routus_test_env/bin/python" -m pip install boto3
PYTHONDONTWRITEBYTECODE=1 "$routus_test_env/bin/python" -m unittest discover -s backend/tests -v
```

테스트는 행사 기간과 입장 마감, 장소 영업시간, 비 올 때 실내 우선, 날씨 조회 실패, 후보 0건, 도보와 활동의 합산, 활동 대안 유지, 도보 조회 상한을 검증한다.
