# Routus 구현 작업 규칙

## 이번 구현의 기준

- 작업에 필요한 구현 명세, 디자인 시안, 기획 자료는 [문서 목차](docs/README.md)에서 찾는다.
- 화면 구성, 전환 동작, 구현 범위는 [docs/specs/screens.md](docs/specs/screens.md)를 기준으로 한다. [HTML 시안](docs/design/app-preview.html)은 화면 구성과 시각 스타일을 참고할 때 사용한다. 내용이 다르면 `docs/specs/screens.md`의 구현 범위를 적용한다.
- 로그인, 회원가입, 계정 연동은 후속 범위다. 이번 구현에서는 시안에 로그인 화면이 있어도 앱 실행과 AI 추천 진입을 로그인 없이 진행한다. [로그인 범위](docs/specs/screens.md#후속-항목--로그인)
- [12월 22일 발표용 통합 기획](docs/planning/routus-integrated-plan.html)은 기존 프로젝트에 적용할 변경 목표다. 검색은 편도 도보와 현장 활동, 1인 예산을 적용한다. 활동 타이머는 두지 않고 선택한 종료 알림을 기기에 한 번 예약한다. 일반 길찾기 종료와 활동 완료를 구분한다.
- [5인 통합 기준](docs/specs/integration.md)에 공통 파일 담당자와 순서를 명시한다. ①이 메인 지도와 앱 연결을 반영하고, ②·③·④는 담당 기능 파일과 공통 계약을 통해 연결한다. [공통 응답 10종](docs/specs/recommendation-cases.json)은 개발 예시다.

### 공통 계약과 담당자별 작업 스펙

작업에 착수할 때 공통 구현 계약과 해당 담당 스펙을 함께 확인한다. 공통 구현 계약에는 Swift 함수와 데이터 타입, HTTP 요청·응답 형식을 정리한다. 담당 스펙에는 작업별 선행 작업, 구현 내용, 완료 기준을 정리한다.

- [공통 구현 계약](docs/specs/shared-contract.md)
- [백엔드·iOS 네트워크 작업 스펙](docs/specs/backend-ios-network.md)
- [① 메인 지도·앱 통합 작업 스펙](docs/specs/main-map-integration.md)
- [② 검색·지역 선택·공통 결과 시트 작업 스펙](docs/specs/search-region-results.md)
- [③ 추천·즐겨찾기 작업 스펙](docs/specs/recommendations-favorites.md)
- [④ 장소 상세·도보 길찾기 작업 스펙](docs/specs/place-detail-walking-route.md)

## 전역 규칙

### 언어

- 답변과 설명은 한국어로 작성한다.

### 자료 조사

- 자료 조사는 반드시 공식 출처(공식 문서, 공식 저장소, 공식 블로그 등)에서 한다.
- 출처가 불분명한 자료는 사용하지 않는다.

### 용어 설명

- 전문 용어를 사용할 경우 이해하기 쉬운 설명을 함께 포함한다.

### 커밋 컨벤션

- 커밋 제목이나 본문에 AI 관련 문구(예: AI 생성 문구, AI 도구 이름, `Co-authored-by: AI` 등)를 추가하지 않는다.
- 커밋 컨벤션은 개발자들이 자주 사용하는 Conventional Commits 형식을 따른다.
  - 형식: `<type>(<scope>): <subject>` (scope는 선택)
  - type 예시: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`, `perf`, `build`, `ci`
- 커밋 제목은 영어로 작성한다. (예: `feat: add user login`)
- 커밋 본문은 한글로 작성하고, 작업한 내용을 목록(`-`)으로 나열한다. (예: `- 로그인 화면 추가`)

#### 커밋 메시지 예시

```
feat(auth): add login API

- 로그인 API 엔드포인트 추가
- JWT 토큰 발급 로직 구현
- 로그인 실패 시 에러 응답 처리
```

### 보안

- 키 파일, 인증서 등 보안과 관련된 파일에는 절대 접근하지 않는다.
- 접근이 필요한 경우 반드시 사용자의 허가를 요청하고, 허가를 받은 뒤에만 접근한다.

## Swift 코드 컨벤션

Routus의 Swift 코드를 작성하거나 수정할 때는 아래 순서로 규칙을 적용한다. 규칙이 충돌하면 앞에 있는 규칙을 우선한다.

1. 이 문서의 Swift 코드 컨벤션
2. [StyleShare Swift Style Guide](https://github.com/StyleShare/swift-style-guide)
3. [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)

### 기본 코드 스타일

- 들여쓰기에는 공백 2칸을 사용한다. 한 줄은 최대 99자로 작성하고, 빈 줄에는 공백을 넣지 않는다. 파일 끝에는 줄바꿈을 둔다.
- 클래스와 구조체 내부에서 인스턴스 멤버를 참조할 때 `self`를 명시한다. 하위 클래스를 두지 않는 클래스는 `final`로 선언하고, 프로토콜을 채택할 때 관련 메서드를 `extension`에 모은다.
- 배열과 딕셔너리는 `[Element]`, `[Key: Value]` 형식을 사용한다. 관련 코드 구분에는 `// MARK:`를 사용한다.
- 가이드의 외부 라이브러리는 사용 예시로 참고한다. 프로젝트 의존성 추가는 팀에서 별도로 결정한다.

### 이름 규칙

- 클래스·구조체·열거형·프로토콜 이름은 `UpperCamelCase`, 함수·변수·상수·열거형 케이스는 `lowerCamelCase`를 사용한다.
- 약어는 이름의 시작에서 소문자(`urlString`), 중간이나 끝에서 대문자(`placeID`)로 쓴다.

### import 규칙

- `import`는 시스템 프레임워크를 먼저, 외부 라이브러리를 다음에 둔다. 두 그룹은 빈 줄로 구분하고 각 그룹 안에서 알파벳순으로 정렬한다.

### 함수 선언과 호출

- 한 줄이 99자를 넘는 함수 선언이나 호출은 여는 괄호 뒤에서 줄을 바꾼다. 매개변수와 인수는 한 줄에 하나씩 공백 2칸 더 들여쓰고, 닫는 괄호는 선언이나 호출을 시작한 줄과 같은 들여쓰기에 둔다.
- 함수 선언의 반환 타입(`-> 타입`)은 닫는 괄호와 같은 줄에 둔다. 함수 호출을 반환하는 줄이 99자를 넘으면 호출 인수를 같은 방식으로 개행한다. `return`은 반환식이 시작되는 줄에 둔다.
- 마지막 인수를 괄호 밖에 쓰는 후행 클로저를 사용할 때는 호출의 닫는 괄호와 클로저의 여는 중괄호를 같은 줄에 둔다.

```swift
self.fetchPlaces(
  region: self.selectedRegion,
  conditions: self.conditions
) { result in
  self.handleResult(result)
}
```

### 조건문과 반복문

- `guard`의 실패 처리가 `return`, `return 값`, `continue`, `break` 중 한 문장이고 들여쓰기를 포함해 전체가 99자 이내면 한 줄로 작성한다.
- 여러 줄로 작성할 때는 `guard`와 `else {`를 각각 별도 줄에 둔다. 쉼표로 구분하는 조건은 한 줄에 하나씩 공백 2칸을 들여쓴다. 실패 처리도 다음 줄에 공백 2칸을 들여쓴다.
- `if`, `for`, `while`의 실행문은 한 문장이어도 중괄호 안에서 개행한다. `else`, `else if`, `catch`는 앞 블록의 닫는 중괄호와 같은 줄에 둔다.

```swift
guard self.isActive else { return }
guard start.index < end.index else { return points }

guard
  self.pending[key]?.id == id,
  let pending = self.pending.removeValue(forKey: key)
else {
  return
}

for caller in pending.waiters.values {
  caller.resume(with: result)
}
```

### 논리 연산자

- 여러 줄에 걸친 조건식은 `&&`, `||`를 다음 줄의 시작에 둔다. 이어지는 각 조건은 첫 번째 조건보다 공백 2칸 더 들여쓴다.

```swift
guard
  self.availableMinutes != nil
    || self.deadline != nil
    || self.preferIndoor != nil
    || self.preferredActivityTypes != nil
    || self.includedPlaceIDs != nil
    || self.excludedPlaceIDs != nil
else {
  return
}
```

### 개행과 빈 줄

- 함수 사이에는 빈 줄을 한 줄 둔다. 연속된 빈 줄은 사용하지 않는다. 여는 중괄호 바로 다음과 닫는 중괄호 바로 앞에는 빈 줄을 두지 않는다.
- 함수와 클로저 안에서는 입력 검증, 데이터 생성, 외부 호출, 결과 검증, 상태 변경처럼 처리 단계가 바뀔 때 빈 줄을 한 줄 둔다. 조건문이나 반복문 뒤에도 같은 기준을 적용한다.
- 같은 목적의 실행문은 붙여 작성한다. 반환문 앞의 빈 줄은 선택 사항이다.

### 프로퍼티와 지역 변수

- 타입에 선언하는 프로퍼티는 같은 역할끼리 붙여 쓰고, 역할이 다른 그룹은 빈 줄 한 줄로 구분한다.
- 함수나 클로저 안의 지역 변수와 상수는 역할이 다르면 빈 줄 한 줄로 구분한다. 같은 목적의 단순한 선언은 붙여 작성할 수 있다.
- 여러 줄에 걸쳐 초기화하는 지역 변수와 상수는 같은 목적이라도 다른 선언이나 실행문과 빈 줄 한 줄로 구분한다. 선언 앞의 빈 줄은 문서화 주석 위에 둔다.

### 메서드 체이닝

- 여러 메서드를 연속으로 호출하는 코드는 전체가 99자를 넘거나 한 호출이라도 여러 줄에 걸치면 메서드마다 개행한다. 각 줄은 호출 대상보다 공백 2칸 더 들여쓰고 마침표로 시작한다.

```swift
/// 숨기지 않은 장소의 이름을 오름차순으로 정렬한 목록이다.
let names = places
  .filter { !self.hidden.contains($0.id) }
  .sorted { $0.name < $1.name }
  .map(\.name)
```

### 클로저

- 클로저는 함수에 전달하거나 변수에 저장할 수 있는 코드 블록이다. 단순한 표현식 하나로 구성되고 99자 이내면 한 줄로 작성할 수 있다. 실행문이 여러 개면 개행한다.
- `$0`, `$1`처럼 매개변수 순서로 값을 참조하는 표기는 의미가 명확한 한 줄 클로저에서만 사용한다. 여러 줄의 클로저는 매개변수가 있으면 이름을 명시한다.

### 비동기 처리와 오류 처리

- `do`와 `catch`를 하나의 묶음으로 보고 앞뒤의 다른 처리 단계와 빈 줄 한 줄로 구분한다.
- 취소 확인, 비동기 호출, 응답 검증, 결과 저장은 각각 빈 줄 한 줄로 구분한다.
- 오류를 의도적으로 무시할 때는 그 이유를 `//` 주석으로 설명한다.

### 문서화 주석

- 접근 수준에 관계없이 독립적으로 작성하는 모든 Swift 선언 바로 위에 `///` 문서화 주석을 작성한다. 타입, 프로토콜, 익스텐션, 초기화 메서드, 함수, 프로퍼티, 열거형 케이스, 지역 변수와 상수를 포함한다.
- `guard let`, `if let`, `while let`의 조건에서 선언하는 변수와 상수, `for`의 반복 변수, `switch`에서 패턴에 맞는 값을 받는 변수와 상수, 클로저 매개변수에는 별도의 문서화 주석을 달지 않는다.
- 첫 문장은 선언의 역할을 자연스러운 한국어 평서문으로 설명한다. 변수와 상수는 값의 의미를, 함수와 메서드는 수행하는 동작을 중심으로 작성한다.
- 사용 조건, 상태 변경, 구현 이유나 제약이 있으면 첫 문장 뒤에 빈 주석 줄(`///`)을 두고 설명한다.
- 매개변수가 있는 선언은 `Parameter` 또는 `Parameters`로 모든 매개변수의 의미를 설명한다. 단위가 있는 값은 단위도 함께 적는다. 값을 반환하는 함수에는 `Returns`로 반환값의 의미를 적고, `throws` 함수에는 `Throws`로 오류가 발생하는 조건을 적는다.
- 기존 코드를 수정할 때는 해당 선언의 문서화 주석도 함께 확인하고, 동작에 맞게 추가하거나 갱신한다.

```swift
/// 현재 추천 상세 요청의 고유 식별자다.
///
/// 취소된 요청의 응답이 뒤늦게 도착해도 새 요청과 구분할 수 있다.
let id = UUID()
```

### 일반 주석

- 실행 과정의 의도, 예외 처리 이유, 구현상의 제약은 `//`로 설명한다. 실행문을 그대로 풀어 쓴 주석은 생략한다.

```swift
// 취소된 요청의 응답이 새 요청의 결과를 덮어쓰지 않도록 한다.
guard self.pending[key]?.id == id else { return }
```

## UIKit과 스토리보드

- iOS 화면은 UIKit으로 구현하고 레이아웃과 화면 구성은 Xcode의 스토리보드에서 관리한다. 모달, 화면 이동, 복귀 상태는 [화면 구현 문서](docs/specs/screens.md)를 따른다.
- 독립적으로 작업하는 화면은 기능 단위로 `.storyboard` 파일을 나누는 것을 기본으로 한다. 메인 지도와 빠른 검색 조건, 지역 선택, 장소 상세는 각각 `MainMap.storyboard`, `QuickSearchConditions.storyboard`, `RegionSelection.storyboard`, `PlaceDetail.storyboard`처럼 구분할 수 있다. 검색 결과, 추천 대기, 활동 진행 카드, 지도만 보기, 길찾기 모드는 메인 지도 안의 상태로 구현한다.
- 스토리보드 사이에서 대상이 정해진 화면은 **Storyboard Reference**와 세그웨이(화면 전환)로 연결한다. 대상 화면에 `Storyboard ID`를 지정하고 참조에 대상 스토리보드와 해당 ID를 설정한다. 버튼이 전환을 시작하는 경우 버튼에서 참조로 세그웨이를 직접 연결한다. [Apple Developer — 스토리보드 분리와 연결](https://developer.apple.com/documentation/technotes/tn3123-refactoring-your-storyboard)
- 선택한 장소 전달이나 하단 시트 높이 설정은 세그웨이의 전환 준비 단계에서 처리한다. [MVVM-C 화면 전환 규칙](#화면-전환)

## 앱 아키텍처 — MVVM-C

화면 표시와 입력 처리, 화면 상태와 동작, 화면 전환, 외부 데이터 조회의 책임을 분리한다. 첫 구현은 메인 지도 탐색 흐름을 담당하는 Coordinator 하나로 시작한다. [Coordinator 패턴 원문](https://khanlou.com/2015/01/the-coordinator/)

| 구성 요소 | 맡는 일 |
| --- | --- |
| **ViewController** | 스토리보드에 연결된 UIKit 화면을 관리한다. 버튼·지도·목록에서 받은 입력을 전달하고, ViewModel이 내보낸 상태를 검색창, 목록, 마커, 경로에 표시한다. 지도 SDK의 뷰와 제스처는 화면 쪽에서 다룬다. |
| **ViewModel** | 화면에 보여줄 상태와 사용자 행동에 따른 상태 변경을 관리한다. 메인 지도 ViewModel은 기준 지역, 검색어와 조건, 검색 중·성공·0건·실패, 재시도에 사용할 입력, 지도만 보기, 길찾기 상태와 복귀 정보를 관리한다. 서비스로부터 받은 응답을 현재 상태에 반영한다. UIKit 화면 객체와 지도 SDK 객체 없이 동작하도록 Swift 값 타입으로 상태를 표현한다. |
| **Coordinator** | 세그웨이가 시작한 전환에서 대상 화면에 필요한 데이터와 ViewModel을 전달하고 표시 방식과 결과 처리 동작을 준비한다. 실행 시점에 대상이 결정되는 전환, 팝업 표시, 시트 닫기, 기존 메인 지도로의 복귀를 담당한다. 지도는 복귀 시점에 메인 지도 ViewModel의 상태를 적용한다. |
| **서비스** | 위치 확인, 지역 검색, 장소 검색, 도보 경로 조회처럼 운영체제나 외부 데이터에 접근하는 작업을 맡는다. 결과와 실패를 앱에서 사용하는 데이터 타입으로 반환한다. ViewModel에 필요한 서비스를 전달하는 방식으로 구성해 실제 제공자 연동 전에도 샘플 데이터로 동작을 확인할 수 있게 한다. |

### 화면 전환

- **버튼에 직접 연결한 세그웨이**는 버튼을 누르면 UIKit이 자동으로 시작한다. 각 전환의 시작 지점은 한 곳으로 정한다. 코드에서 시작하는 세그웨이는 버튼에 직접 연결하지 않은 경우에만 `performSegue(withIdentifier:sender:)`로 실행한다. [Apple Developer — 스토리보드 참조](https://developer.apple.com/documentation/technotes/tn3123-refactoring-your-storyboard)
- **ViewController**는 `prepare(for:sender:)`에서 세그웨이의 대상 화면과 전환에 필요한 입력을 **Coordinator**에 전달한다. Coordinator는 대상 화면에 데이터와 ViewModel을 주입하고, 표시 옵션과 제출·선택·취소 후 동작을 설정한다. [Apple Developer — UIKit 화면 표시와 전환](https://developer.apple.com/documentation/uikit/showing-and-hiding-view-controllers)
- 메인 지도의 검색 진입 요소와 `지역 직접 선택` 버튼은 각각 장소 검색과 지역 선택 시트로 연결한다. Coordinator는 장소 검색에 현재 검색어를 전달하고 제출 결과를 지도에 반영한다. 지역 선택에서는 시트의 중간·큰 높이를 설정하고 선택한 지역과 좌표를 지도에 전달한다. `AI 추천`과 `조건 수정`에서도 현재 적용 조건을 같은 방식으로 전달한다.
- 실행 시점에 대상 화면이 결정되거나 기존 화면으로 복귀하는 흐름은 Coordinator가 수행한다. 검색 결과 표시, 지도만 보기, 길찾기 시작·종료 이후의 지도 갱신은 메인 지도 ViewModel의 상태 변경으로 처리한다. 복귀할 때는 [화면 구현 문서](docs/specs/screens.md)에 정리된 검색 결과, 지도 중심과 확대 정도, 목록의 표시 여부와 스크롤 위치를 복원한다.

### 기능별 폴더 배치

앱 소스는 [Routus/Routus](Routus/Routus) 아래에서 기능별로 관리한다. 기능 안에 여러 화면이 있으면 화면 단위로 한 번 더 나누고, 실제로 필요한 역할의 폴더만 만든다.

| 경로 | 배치 기준 |
| --- | --- |
| `App/` | 앱과 장면의 시작 코드, 최상위 Coordinator, 서비스 연결을 둔다. |
| `Features/<기능>/View/` | 스토리보드와 ViewController를 함께 둔다. 화면 전용 셀과 구성 요소는 필요에 따라 `Cells/`, `Components/`로 나눈다. |
| `Features/<기능>/ViewModel/` | 화면 상태와 사용자 입력을 처리하는 코드를 둔다. |
| `Features/<기능>/Coordinator/` | 화면 전환, 데이터 전달과 결과 처리를 준비하는 코드를 둔다. |
| `Features/<기능>/Model/` | 해당 기능에서만 쓰는 데이터 타입과 규칙을 둔다. |
| `Features/<기능>/Data/` | 기능 전용 저장소와 저장소의 동작을 정의한 프로토콜을 둔다. |
| `Services/` | 서버 통신은 `Network/` 아래에서 조회 대상별로 나눈다. 위치, 지도 설정, 알림, 공통 저장소, 샘플 구현도 각각 구분한다. |
| `Shared/` | 여러 기능이 함께 쓰는 모델, 프로토콜, UI, 익스텐션, 계산·표시 도구를 각각 `Models/`, `Protocols/`, `UI/`, `Extensions/`, `Utilities/`에 둔다. |
| `Resources/` | 이미지와 색상 카탈로그, 글꼴, 번역, 앱 시작 스토리보드와 샘플 JSON을 둔다. |

- 독립적인 주요 타입은 파일을 분리하고 대표 타입 이름을 파일명으로 쓴다. 특정 타입에 종속된 작은 타입은 함께 둘 수 있다.
- 화면을 여는 위치와 기능의 담당 범위가 다를 수 있다. 마이페이지에서 여는 활동 기록과 월간 요약은 `Features/Activity/History/`와 `Features/Activity/MonthlySummary/`에서 관리한다.
- 검색 결과는 `Features/MainMap/SearchResults/`에 두고 메인 지도의 ViewModel을 공유한다. 화면마다 별도의 ViewModel이나 Coordinator를 만들 필요는 없다.
- 파일을 이동할 때는 테스트 실행 스크립트의 소스 경로, 문서 링크와 리소스의 상대 경로도 확인한다. 스토리보드 이름과 화면 식별자가 바뀌면 해당 참조와 호출부를 함께 갱신한다.

## Git 브랜치 전략

GitHub Flow의 작업 브랜치와 PR 리뷰 절차를 `develop`을 중심으로 적용한다. PR(Pull Request)은 코드 변경을 검토하고 대상 브랜치에 병합하기 위한 요청이다. [GitHub Flow 공식 문서](https://docs.github.com/en/get-started/using-github/github-flow)

| 브랜치 | 역할 |
| --- | --- |
| `main` | 저장소 기본 브랜치이자 배포 기준이다. 배포할 때 검증된 `develop`을 PR로 반영한다. |
| `develop` | 개발 통합 브랜치다. 새 작업 브랜치를 여기서 만들고, 리뷰와 필요한 검증을 마친 변경을 PR로 병합한다. |
| 작업 브랜치 | 최신 `develop`에서 작업 단위로 분기한다. 이름은 `feat/region-selector`, `fix/search-retry`, `docs/screen-flow`처럼 작업 내용을 드러낸다. |

1. 최신 `develop`에서 작업 브랜치를 만들고 변경 사항을 커밋한다.
2. `develop`을 대상으로 PR을 열고 리뷰와 필요한 검증을 진행한다.
3. 검증이 끝나면 작업 브랜치를 `develop`에 병합하고 해당 작업 브랜치를 정리한다.
4. 배포할 변경이 준비되면 `develop`에서 `main`으로 PR을 열고 확인 후 병합한다.

작업 PR과 배포 PR은 모두 GitHub의 기본 **Create a merge commit** 방식으로 병합한다. 이 방식은 개별 작업 커밋을 보존하고 병합을 기록하는 커밋을 추가한다. 작업 커밋과 병합 커밋 메시지에는 위의 커밋 컨벤션을 적용한다. [GitHub 병합 방식 공식 문서](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/about-merge-methods-on-github)
