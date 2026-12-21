# 개발용 지도 설정 API

PR 13-2는 개발자가 iOS 카카오맵 초기화에 필요한 네이티브 앱 키를 조회하는 서버를 추가한다.
기존 검색 Lambda와 앱의 지도 초기화 코드는 그대로 둔다. iOS에서 설정을 받아 Keychain에
보관하고 갱신하는 작업은 후속 범위다.

## 접근 범위

- 개발 전용 HTTP API → 전용 Lambda → 해당 함수의 환경 변수 순서로 처리한다.
  기존 검색 함수, 장소 데이터, 카카오 REST 키, 추천 서명 키에 접근할 필요가 없다.
- 개발자마다 별도 토큰을 쓴다. Bearer 방식은 토큰 원문을 가진 사람이 요청할 수 있다는 뜻이다.
  플랫폼과 번들 ID는 요청자가 직접 쓸 수 있다. 이 검사는 실제 앱이나 기기를 인증하지 않는다.
  App Attest는 포함하지 않는다. 배포용 앱에 개발 토큰을 넣지 않는다.
- 개발 전용 카카오 앱과 등록된 iOS 번들 ID를 권장한다. 토큰 폐기 후에도 이미 전달된 키는
  기기에 남을 수 있다. 네이티브 키가 유출되면 카카오 측 키 교체와 서버 버전 갱신도 검토한다.

## 1. 개발자별 7일 토큰 준비

각 개발자가 자신의 Mac에서 저장소 루트로 이동해 고유한 별칭으로 한 번 실행한다.
별칭은 영문, 숫자, 밑줄, 하이픈으로 1~32자다.

```bash
python3 -B -m backend.issue_map_token dev01 | pbcopy
```

1. 32바이트 난수로 만든 토큰 원문은 클립보드로 복사된다. 개인 비밀번호 관리자에 보관하고
   `pbcopy < /dev/null`로 비운다. 클립보드 기록·동기화에 주의한다.
   터미널 녹화, 출력 저장, `2>&1`, `tee`를 쓰지 않는다.
2. 터미널에 따로 표시되는 JSON만 설정 담당자에게 비공개로 전달한다. `sha256`은 원문과 대조할
   검증값이고 `expiresAt`은 발급 시각부터 7일 뒤의 유닉스 시각(1970년 UTC 기준 초)이다.
   원문은 전달하지 않는다. 키, 토큰, 등록 정보는 Git이나 이슈에 올리지 않는다.
3. 담당자는 아래 구조처럼 각 개발자의 항목을 **하나의 JSON 객체**로 합친다.
   아래 값은 설명용이다. 실제 발급 도구가 출력한 값으로 채운다.

```json
{
  "dev01": {"sha256": "<64자리 소문자 16진수>", "expiresAt": 1800000000},
  "dev02": {"sha256": "<다른 검증값>", "expiresAt": 1800000100}
}
```

## 2. 새 Lambda 배포

1. 개발 리전의 Lambda 콘솔에서 새 함수(예시 `routus-dev-map-configuration`)를 만든다.
   Python 3.12와 기본 로그 기록용 새 실행 역할을 사용한다. 기존 검색 함수와 역할을 공유하지 않는다.
2. [map_configuration.py](../../backend/map_configuration.py)만 새 함수에 넣고
   핸들러를 `map_configuration.lambda_handler`로 설정한다. 콘솔 기본 파일
   `lambda_function.py`에 붙여넣었다면 `lambda_function.lambda_handler`를 쓴다.
   발급 도구는 올리지 않는다. Deploy를 누른다.
3. 새 함수의 구성 → 환경 변수에서 다음 다섯 항목을 저장한다.

| 이름 | 값 |
| --- | --- |
| MAP_DEV_TOKEN_HASHES | 위에서 합친 JSON. 초기 접근 차단 시 `{}` |
| MAP_ALLOWED_BUNDLE_ID | Xcode 앱 타깃의 실제 Bundle Identifier와 대소문자까지 동일하게 입력 |
| KAKAO_NATIVE_APP_KEY | 개발용 카카오 네이티브 앱 키 |
| MAP_CONFIG_VERSION | 최초 `1`. 키를 바꿀 때마다 증가 |
| MAP_CONFIG_REFRESH_SECONDS | 예시 `86400`. 다음 설정 확인까지 권장하는 초 단위 간격 |

버전과 갱신 간격은 1~999999999의 정수다. 환경 변수 전체 크기 제한은 4KB다.
개발 팀 규모에서만 사용하고 환경 변수 조회·편집 권한을 제한한다. 운영 전환 시에는
AWS가 권장하는 Secrets Manager 등 별도 보관 방식과 앱 인증을 다시 설계한다.

## 3. API Gateway 연결

1. 별도 HTTP API를 만들고 위 새 Lambda에만 연결한다. 기본 스테이지 `$default`와
   자동 배포를 사용한다. 주소에 스테이지를 추가하지 않는다.
2. 정확히 `POST /dev/config/map` 경로 하나를 생성하고 Lambda 통합의 페이로드 형식은
   `2.0`으로 설정한다. `/dev`는 경로의 일부다. 모든 요청을 받는 `$default` 경로나
   별도 함수 URL은 만들지 않는다. 함수 호출 권한은 해당 API의 경로로 제한한다.
3. 개발 토큰은 함수에서 검사한다. 비용과 과다 호출 완화를 위해 경로별 초당 2회, 순간 5회
   제한부터 시작할 수 있다. 제한은 인증을 대신하지 않는다. 요청 헤더·본문, 응답 본문,
   환경 변수는 로그에 기록하지 않는다. 진단에는 요청 ID, 상태 코드, 처리 시간만 사용한다.

## 4. 요청과 응답

HTTPS로 `Authorization: Bearer <개인 토큰>`과 `Content-Type: application/json`을 보낸다.
쿼리 문자열 없이 UTF-8 JSON 본문을 1024바이트 이내로 보낸다. 중복 필드와 추가 필드는 거부한다.

```json
{"platform":"ios","bundleID":"example.Routus","currentVersion":null}
```

첫 요청이나 로컬 키가 없을 때는 `currentVersion`을 생략하거나 null로 보낸다.
키가 있으면 저장한 양의 정수 버전을 보낸다. 다른 버전이면 HTTP 200과 함께 키를 전달한다.

```json
{"version":1,"updated":true,"refreshAfterSeconds":86400,"nativeAppKey":"<예시>"}
```

같은 버전이면 키 필드를 생략한다. 기존 키를 유지한다. 모든 함수 응답에
`Cache-Control: no-store`를 적용한다. 갱신 간격은 개발자 토큰의 만료 기한을 연장하지 않는다.

```json
{"version":1,"updated":false,"refreshAfterSeconds":86400}
```

| HTTP | 함수 오류 코드 | 확인할 항목 |
| --- | --- | --- |
| 400 | invalid_request | 본문 형식, 버전, 크기와 쿼리 문자열 |
| 401 | unauthorized | 토큰 누락, 오입력, 만료 또는 폐기 |
| 403 | forbidden | 플랫폼과 허용 번들 ID |
| 404 / 405 | not_found / method_not_allowed | 경로와 POST 방식 |
| 503 | config_unavailable | 등록 JSON, 환경 변수 누락, 중복 별칭·검증값, 초 단위 만료값 |

오류 본문은 `{"error":{"code":"unauthorized","message":"지도 설정 접근 권한을 확인해 주세요."}}` 형태다.
게이트웨이가 먼저 거절한 요청은 404, 429 등 다른 응답 형식일 수 있다.

## 5. 검증과 폐기

로컬에서 가짜 값만 사용하는 검사를 실행한다.

```bash
python3 -B -m unittest -v backend.tests.test_map_configuration
```

배포 후 아래 예시에서 호스트를 새 HTTP API의 실제 기본 호스트로 교체한다.
토큰은 숨김 입력하고 원문과 키를 출력하지 않는다. 리디렉션을 따라가지 않는다.

```bash
python3 - <<'PY'
import getpass, http.client, json
host = "REPLACE.execute-api.ap-southeast-2.amazonaws.com"
bundle = input("Bundle ID: ")
token = getpass.getpass("개인 토큰: ")
def check(value, version=None):
    conn = http.client.HTTPSConnection(host, timeout=10)
    headers = {"Content-Type": "application/json"}
    if value:
        headers["Authorization"] = "Bearer " + value
    body = json.dumps(dict(platform="ios", bundleID=bundle, currentVersion=version))
    conn.request("POST", "/dev/config/map", body, headers)
    response = conn.getresponse()
    data = json.loads(response.read())
    conn.close()
    print(response.status, data.get("version"), data.get("updated"), bool(data.get("nativeAppKey")))
    return response.status, data
assert check(None)[0] == 401
status, fresh = check(token)
assert status == 200 and fresh["updated"] and fresh["nativeAppKey"]
status, same = check(token, fresh["version"])
assert status == 200 and same["updated"] is False and "nativeAppKey" not in same
PY
```

- 재발급할 때는 같은 별칭의 등록 항목만 교체하고 다른 개발자의 항목은 유지한다.
  만료 시각부터 기존 토큰은 거절된다. 유효 기간이 현재보다 7일 넘게 남은 값은 설정 오류다.
- 즉시 폐기하려면 해당 별칭을 제거하고 저장한다. 함수 설정 갱신 완료 후 첫 조회가 401인지,
  다른 개발자는 200인지 확인한다. 폐기된 토큰으로 위 예시를 실행하면 첫 인증 요청의
  성공 검사가 실패하는 것이 정상이다. 전체 접근을 막을 때는 빈 객체 `{}`를 저장한다.
- 키 교체 시 키와 버전을 한 번에 갱신한다. 잘못된 설정을 복구할 때도 새 버전을 사용한다.
  기존 검색 경로가 그대로 응답하는지 별도로 확인한다.

## 공식 참고 자료

[HTTP API Lambda 통합](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-lambda.html) ·
[Lambda 환경 변수](https://docs.aws.amazon.com/lambda/latest/dg/configuration-envvars.html) ·
[HTTP API 호출 제한](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-throttling.html) ·
[Python secrets](https://docs.python.org/3/library/secrets.html)
