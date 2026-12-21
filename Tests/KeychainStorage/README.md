# iOS 공통 Keychain 저장소

[KeychainStore](../../Routus/Routus/Services/Persistence/KeychainStore.swift)는 iOS가 관리하는
Keychain에 작은 데이터 한 건을 저장한다. 저장소 자체는 네트워크를 호출하지 않는다.
이번 단계에는 지도 키 이관, 앱 시작 흐름 변경, 설정 갱신 정책이 포함되지 않는다.

## 호출 계약

`SecureDataStore`를 필요한 곳에 주입한다. 한 기능에서는 같은 인스턴스를 공유해
저장과 삭제를 순서대로 처리한다. 서로 다른 인스턴스 사이의 실행 순서는 보장하지 않는다.

| 항목 | 동작 |
| --- | --- |
| `service` | 기능을 구분하는 고정 이름이다. 이름이 바뀌면 기존 항목을 찾지 못한다. |
| `key` | 서비스 내 항목 이름이다. 이름에 비밀값이나 개인정보를 넣지 않는다. |
| `save(_:forKey:)` | 처음에는 추가하고 중복이면 같은 항목을 갱신한다. 기존 값을 먼저 삭제하지 않는다. |
| `data(forKey:)` | 없으면 `nil`, 빈 바이트를 저장했으면 `Data()`를 반환한다. |
| `remove(forKey:)` | 지정한 한 건만 삭제한다. 이미 없으면 성공한다. |

다음 예시는 가상의 데이터만 사용한다. 비동기 함수 안에서 실행한다.

```swift
/// 연습용 서비스와 테스트 데이터다.
let store: any SecureDataStore = KeychainStore(service: "com.routus.example")
try await store.save(Data("sample".utf8), forKey: "item")
/// 데이터 형식과 유효성은 호출하는 기능에서 확인한다.
let saved = try await store.data(forKey: "item")
try await store.remove(forKey: "item")
```

- 서비스나 항목 이름이 비어 있거나 공백뿐이면 `KeychainError.invalidIdentifier`가 발생한다.
- 시스템이 조회 성공을 반환해도 데이터 형식이 다르면 `invalidResponse`로 처리한다.
- 나머지 시스템 오류는 `status(OSStatus)`로 전달한다. 예를 들어 잠금 때문에 읽지 못하면
  미저장으로 판단해 새 값으로 덮어쓰지 말고 잠금 해제 후 다시 시도한다.
- 앱 기본 접근 그룹에서 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`를 사용한다.
  기기를 잠금 해제한 동안 읽을 수 있고 다른 기기로 이전되지 않는다. iCloud 동기화도 끈다.
  Keychain은 기기 내 저장을 보호한다. 서버 인증과 사용 중인 값의 노출 방지는 별도 과제다.

## 실행 방법

저장소 루트에서 Xcode와 iOS 시뮬레이터 런타임이 설치된 Mac으로 실행한다.

```bash
bash Tests/KeychainStorage/run.sh
bash Tests/KeychainStorage/simulator.sh
```

1. 첫 명령은 Swift 5와 6 언어 모드에서 각각 다섯 묶음을 검사한다. 메모리 대역으로
   시스템 호출을 교체해 읽기, 중복 갱신, 반복 삭제, 동시 저장, 보호 속성, 잘못된 이름, 접근 실패,
   예상과 다른 응답을 확인한다. Mac의 실제 Keychain에는 접근하지 않는다.
2. 두 번째 명령은 별도 식별자의 검사 앱을 새 임시 iPhone 17에 설치한다.
   첫 실행에서 가상 데이터를 추가하고 변경한다. 앱을 종료한 뒤 같은 기기에서 다시 열어
   변경한 데이터와 빈 값이 유지되는지, 삭제 시 다른 서비스나 항목에 영향이 없는지 확인한다.
   `PASS write`와 `PASS read`가 모두 출력되면 성공이다.
3. 검사 종료 시 직접 만든 임시 기기와 빌드 폴더만 삭제한다. 테스트 앱은 Routus의
   실제 설정 파일과 SDK를 포함하지 않는다. 실기기의 잠금 동작과 백업 복원은 검증하지 않는다.

## 최초 검증 결과

Xcode 27.2에서 Swift 5와 6 검사가 각각 다섯 묶음 모두 통과했다.
iPhone 17 시뮬레이터(iOS 27.2)에서 서로 다른 두 프로세스로 `PASS write`와
`PASS read`를 확인했다. 실제 Routus 앱은 시뮬레이터용 Debug 빌드까지 확인했다.
저장소를 앱의 지도 초기화에 연결하는 작업은 후속 범위다.

## Apple 공식 문서

- [Keychain에 항목 추가](https://developer.apple.com/documentation/security/adding-a-password-to-the-keychain)
- [항목 갱신과 삭제](https://developer.apple.com/documentation/security/updating-and-deleting-keychain-items)
- [잠금 해제 및 기기 전용 접근 조건](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly)
