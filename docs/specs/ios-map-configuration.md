# iOS 개발용 지도 설정 서비스

PR 13-3은 개발용 지도 설정 API와 [공통 Keychain 저장소](../../Tests/KeychainStorage/README.md)를
연결한다. 현재 앱은 아직 이 서비스를 호출하지 않는다. 실제 SDK 초기화, 기존 키 제거,
화면의 오류 안내와 재시도 연결은 PR 13-4에서 진행한다.

## 개발자 설정

1. 개발자 토큰을 발급하고 서버 담당자가 검증값과 만료 시각을 등록했는지 확인한다.
   토큰 원문은 개인 암호 관리자에서 관리한다. 서버는 7일 토큰을 사용한다.
2. Xcode의 Product → Scheme → Manage Schemes에서 Routus 스킴을 복제한다.
   복제한 개인 스킴의 Shared 체크를 해제한다. 원본 공유 스킴은 변경하지 않는다.
3. 개인 스킴의 Edit Scheme → Run → Arguments → Environment Variables에
   `ROUTUS_MAP_DEV_TOKEN`을 추가한다. 값은 43자 토큰 원문만 입력한다.
   Bearer 접두어나 따옴표, 등록용 JSON, 카카오 키는 붙이지 않는다.
4. Run의 Build Configuration은 Debug를 사용한다. 앱 번들 ID가 서버의 허용값과
   일치해야 한다. Scheme에 값이 평문으로 남을 수 있으므로 사용자 설정 파일, 화면 캡처,
   로그와 Git 변경 사항에 토큰이 들어가지 않도록 한다.
5. 개인 스킴으로 Xcode에서 실행할 때만 해당 실행 환경이 전달된다.
   시뮬레이터 홈 화면에서 직접 실행하면 환경 변수가 없을 수 있다.
   토큰을 교체한 뒤에는 실행 중인 앱을 종료하고 개인 스킴으로 다시 실행한다.

## 호출 계약

지도 설정 전용 [클라이언트](../../Routus/Routus/Services/MapConfiguration/MapConfigurationClient.swift)는
검색 API와 분리된 고정 HTTPS 주소로 `POST /dev/config/map`을 전송한다.
요청 본문에는 `platform`(ios), `bundleID`, 재사용할 키가 있을 때만 `currentVersion`을 넣는다.
인증에는 Authorization 헤더를 사용하며 리디렉션을 거절한다.

[서비스](../../Routus/Routus/Services/MapConfiguration/MapConfigurationService.swift)는
앱 실행 중 하나만 만들고 같은 인스턴스를 공유한다. 아래 코드는 다음 단계에서 사용할 예시다.
오류를 처리할 수 있는 비동기 함수 안에서 호출한다.

```swift
#if DEBUG
/// 개인 스킴에서 개발용 설정을 읽는다.
let configuration = try MapConfigurationService.development()
/// SDK에 전달할 키이며 로그에 남기지 않는다.
let nativeAppKey = try await configuration.nativeAppKey()
#endif
```

Release에는 개발용 환경 변수를 읽는 `development()`가 없다. 운영 인증은 별도 범위다.

## 저장과 갱신

- Keychain 서비스 이름은 앱 번들 ID에 `.dev.map`을 붙인다. `configuration.v1` 한 건에
  키, 버전, 마지막 서버 확인 시각, 확인 간격(초), 인증 범위 검증값을 함께 저장한다.
  토큰 원문은 저장하지 않는다. 인증 범위는 번들 ID와 토큰으로 계산한 SHA-256 값이다.
- 토큰이나 번들이 바뀌거나 저장값이 손상되면 기존 항목을 지우고 버전 없이 요청한다.
  토큰이 없거나 형식이 잘못되면 저장값을 조회하기 전에 `invalidCredentials`로 종료한다.
- 마지막 확인 후 서버가 지정한 간격(최대 86,400초) 미만이면 저장된 키를 반환한다.
  경계 시각부터 또는 시계가 뒤로 이동하면 서버를 다시 조회한다. 백그라운드 타이머는 없다.
- `updated: false`이면 기존 키를 유지하고 확인 시각과 간격을 갱신한다.
  `updated: true`이면 변경된 버전과 키를 저장한다. 응답이 요청 버전과 모순되면 거부한다.
- 동시 호출은 한 번의 조회를 공유한다. 대기자 한 명을 취소해도 공용 갱신은 계속된다.

| 상황 | 서비스 결과와 복구 방법 |
| --- | --- |
| 401 또는 403 | 해당 Keychain 항목 삭제 후 `accessDenied` 반환. 토큰 등록 상태와 번들 ID 확인 |
| 연결 실패, 429, 5xx | 이전 항목의 확인 시각을 유지하고 오류 반환. 다음 호출에서 다시 조회 |
| 유효하지 않은 응답 | `invalidResponse` 반환. 기존 항목을 덮어쓰지 않음 |
| Keychain 읽기·쓰기·삭제 실패 | `storage` 반환. 저장소 접근이 복구된 후 다시 호출 |

서버에서 토큰이 만료·폐기돼도 다음 갱신 전에는 로컬 캐시를 사용할 수 있다.
현재 API는 토큰 만료 시각을 앱에 제공하지 않는다. 인증 거절을 확인하면 저장 항목을 지우지만
이미 초기화한 SDK나 이전에 전달된 키까지 무효화하지는 않는다. 갱신 기한이 지난 뒤에는
통신 실패 시에도 이전 키를 반환하지 않는다.

## 로컬 검증

저장소 루트에서 실행한다.

```bash
Tests/MapConfiguration/run.sh
bash Tests/KeychainStorage/run.sh
```

Swift 5와 6에서 각각 검사한다. 지도 설정 검사는 가짜 토큰과 URLProtocol, 메모리 저장소,
테스트용 시계를 사용한다. 실제 AWS나 개인 Keychain에 접근하지 않는다.
실제 시뮬레이터에서 앱 시작 및 지도 표시를 확인하는 작업은 SDK를 연결한 후 진행한다.
