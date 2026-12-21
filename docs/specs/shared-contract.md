# Routus 공통 구현 계약

2026.12.18 발표 버전의 목표 계약입니다. 서버와 앱에서 기존 형식을 유지하면서 적용합니다. [5인 통합 순서](integration.md)와 [예제 데이터](recommendation-cases.json)를 함께 확인합니다. 백엔드와 ①이 공통 자료형·서비스 선언과 샘플을 먼저 검토용 PR로 전달합니다. 공개 선언을 바꿀 때는 호출하는 담당자와 합의하고 이 문서·샘플·관련 호출부를 함께 갱신합니다.

개발용 `POST /dev/config/map`은 [지도 설정 API 계약](map-configuration.md)을 따른다. 기존 검색 API와 별도 호스트를 사용하며 같은 버전이면 키 필드를 생략한다.

## Swift 이름과 함수

`makeMapDisplay()`는 동기 방식으로 화면별 표시 객체를 반환한다. `attach(to:)` 또는 길찾기 사전 준비용 `prepareEngine()` 호출 시 SDK 초기화를 공유한다. 설정 조회와 엔진 생성 실패는 `mapDisplay(_:didFailWith:)`로 전달하며 준비가 끝나면 `mapDisplayDidBecomeReady(_:)`를 호출한다.

개발용 지도 키는 [지도 설정 서비스 계약](ios-map-configuration.md)에 따라 공유한 인스턴스의 `nativeAppKey() async throws -> String`으로 조회한다.
팀 내부 Debug와 Release는 개인 스킴 토큰을 우선하고 입력이 없을 때만 Keychain에 등록된 토큰을 사용한다. 인증 거절 시 토큰과 설정을 함께 삭제한다.

```swift
protocol PlaceSearchService {
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse
}

protocol LocationService {
  func currentCoordinate() async throws -> Coordinate
}

protocol WalkingRouteService {
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute
}

@MainActor
protocol FavoritesStore {
  func loadFavorites() throws -> [FavoritePlace]
  func save(_ place: Place, recommendation: Recommendation?) throws
}
```

- Swift는 기존 저장소 규칙을 적용합니다. 타입과 스토리보드 ID는 `UpperCamelCase`, 함수·속성·JSON 키는 `lowerCamelCase`를 사용합니다. Swift는 약어를 `placeID`, `imageURL`로 쓰고 JSON의 `imageUrl`은 응답을 Swift로 변환하는 곳에서 매핑합니다. `Place.id`는 검색 모드나 화면이 바뀌어도 같은 장소를 가리키는 안정적인 문자열입니다.

- `MainMapViewModel`의 화면 입력은 `submitSearch(_ request: PlaceSearchRequest)`, `retrySearch()`, `selectRegion(_ region: SearchRegion)`, `retryWalkingRoute()`, `endWalkingRoute()`를 사용합니다. UIKit 작업 및 화면 상태 전달은 메인 실행 흐름에서 처리합니다. `MainMapCoordinator`는 `openPlace(_ place: Place, mode: PlaceSearchMode)`와 `startWalkingRoute(to place: Place)`로 전환을 처리합니다. 즐겨찾기에서 여는 일반 상세에는 `.keyword`를 전달합니다.

- 스토리보드에서 생성한 뒤 화면을 구성할 때는 `MainMapCoordinator`가 해당 ViewModel과 입력 값을 전달합니다. `MainMapViewModel`은 SDK에 의존하지 않는 값으로 검색·경로·복귀 상태를 한 곳에서 관리합니다.

## Swift 데이터

| 타입 | 필드 또는 케이스 |
| --- | --- |
| `Coordinate` | `latitude: Double`, `longitude: Double`. 위도·경도 순서. |
| `SearchRegion` | `id: String`, `name: String`, `center: Coordinate`. 수동 지역 선택과 기준 위치 상태에 사용. |
| `PlaceSearchRequest` | `.keyword(center: Coordinate, keyword: String, filters: SearchFilters)`, `.conditions(center: Coordinate, keyword: String?, filters: SearchFilters, preferences: RecommendationPreferences?)`, `.nearby(center: Coordinate)`. |
| `PlaceSearchMode` | `.keyword`, `.conditions`, `.nearby`. |
| `SearchFilters` | `maxDistanceMeters: Int?`, `maxBudgetKRWPerPerson: Int?`. 거리와 예산은 각각 미터와 원 단위. |
| `RecommendationPreferences` | 기존 `availableTime: String?`은 이전 요청에만 사용. 신규 필드는 아래 표를 따른다. |
| `PlaceSearchResponse` | `places: [Place]`, `recommendationUnavailable: Bool`, `walkingEvaluationIncomplete: Bool`. 서버 순서, 추천 생성 여부, 도보 평가를 끝내지 못한 후보가 있는지 전달. |
| `Place` | `id: String`, `name: String`, `category: String`, `coordinate: Coordinate`, `distanceMeters: Int?`, `details: PlaceDetails?`, `recommendation: Recommendation?`. |
| `PlaceDetails` | `address: String?`, `summary: String?`, `imageURL: URL?`, `rating: Double?`, `reviewCount: Int?`, `openingHoursText: String?`, `priceKRWPerPerson: Int?`. |
| `Recommendation` | `activityName: String`, `reason: String?`, `estimatedDurationSeconds: Int?`, `estimatedCostKRWPerPerson: Int?`와 아래 확장값. |
| `FavoritePlace` | `place: Place`, `recommendation: Recommendation?`. 저장할 활동은 별도 필드의 값을 사용. |
| `WalkingRoute` | `coordinates: [Coordinate]`, `distanceMeters: Int`, `expectedTravelTimeSeconds: Int`, `guidanceByIndex: [Int: String]`. 구간 시작 좌표의 순번별 안내 문구이며 기본값은 빈 사전이다. |

### 검색 모델 확장

새 필드는 기존 호출부와 저장 데이터에서 빠질 수 있도록 Swift에서는 기본값을 두고 선택값으로 읽는다. 아래 필수 여부는 **신규 조건 검색의 전송 기준**이다. 선택값이 없는 키는 생략한다. 모든 시각은 시간대가 포함된 ISO 8601 문자열로 주고받고 앱 안에서는 `Date`로 비교한다. 서울 기준으로 표시한다.

| 위치 | Swift 속성 및 단위 | 규칙 |
| --- | --- | --- |
| 요청 preferences | `availableMinutes: Int?`, `deadline: Date?` | 5~180분, 5분 단위와 절대 마감 필수. 재시도 때 최초 값을 복사한다. |
| 요청 preferences | `activityTypes: [String]?`, `preferIndoor: Bool?` | 이번 선택. 기본 빈 목록과 false. |
| 요청 preferences | `preferredActivityTypes: [String]?` | 동의한 기기의 양수 상위 최대 2개. 미동의 시 키 생략. |
| 요청 preferences | `includedPlaceIDs: [String]?`, `excludedPlaceIDs: [String]?` | 포함 생략은 전체, 빈 포함은 대상 없음. 제외 기본 빈 배열, 충돌 시 제외 우선. |
| 추천 | `activityID: String?`, `activityType: String?`, `rank: Int?` | 신규 결과 필수. 장소당 하나, 1부터 연속. ID 문자열을 파싱해 유형을 복원하지 않는다. |
| 추천 | `walkingDurationSeconds: Int?`, `estimatedDurationSeconds: Int?`, `totalDurationSeconds: Int?` | 신규 결과 필수. 순서대로 편도 도보, 현장 활동, 둘의 합. 정수 초. |
| 추천 | `estimatedCostKRWPerPerson: Int?`, `reason: String?` | 가격은 1인 필수 원화. 미확인은 누락. 정상 응답에서 이유는 필수다. 최종 AI 추천이 1~4곳이면 서버가 유효 장소를 5곳까지 보충하고 보충 항목에는 도보와 활동의 합계로 이유를 작성한다. 전체 대체 추천만 이유를 생략한다. |
| 추천 | `calculatedAt: Date?`, `hoursVerified: Bool?`, `earliestArrivalAt: Date?`, `latestArrivalAt: Date?` | 최종 검증 시각·일정 확인 여부·영업 구간 시작·허용 도착 상한. 일정 미확인 시 시작만 생략한다. |

`Place`와 `Recommendation`의 저장용 인코딩과 복원을 함께 갱신한다. 새 필드 없는 기존 즐겨찾기도 읽고 없는 값은 추정하지 않는다. 신규 응답의 필수값 누락·총합 불일치는 응답 해석 실패로 처리한다. 예전 저장 항목은 재추천 전 확정할 수 없다.

## 검색과 경로 상태

- ① `RecommendationSession`은 `sessionID: UUID`, `generation: Int`, `submittedAt: Date`, `deadline: Date`, 요청과 기준 지역, `seenPlaceIDs`·`hiddenPlaceIDs`(각 `Set<String>`), 펼침 상태와 직전 성공 결과를 보관한다. 제출마다 새 탐색, 요청마다 새 번호다. 취소·지역 변경·종료 시 이전 번호를 무효화한다.
- `SearchState`의 `idle`, `loading(request:)`, `results(mode:response:)`, `empty(mode:)`, `walkingEvaluationIncomplete`, `failed(request:previousResults:walkingRouteUnavailable:)`를 유지한다. 결과가 있으면 두 미확인 표시를 결과와 함께 전달한다. 사용자가 취소하면 직전 `MapBrowsingSnapshot`으로 돌아가고 이전 응답이 새 결과를 덮지 않도록 번호를 검사한다.
- ② `RecommendationResultsPage`는 서버 원본 순서에서 만료·숨김 항목만 제거한다. `visiblePlaces: [Place]`, `canExpand: Bool`, `expand()`를 제공한다. 최초 최대 3개, 확장 후 최대 10개다. 공개한 장소와 직접 연 대안을 ①에 전달한다. ①은 재추천 시 두 집합의 합집합을 중복 제거해 전송한다.
- 지역 변경은 마감 유지·제외 초기화, 저장 범위를 전체로 바꾸면 포함 키도 생략한다. 이전 장소 다시 보기는 제외만 지운다. 결과 초기화·다른 검색 시작·앱 재시작은 탐색을 끝낸다. 탭 이동·시트 닫기·뒤로 가기는 종료가 아니다.
- `WalkingRouteState`는 `idle`, `loading(origin:destination:)`, `loaded(origin:destination:route:)`, `failed(origin:destination:)`를 유지한다. 안내 시작 전 취소는 지도 중심·확대, 검색·결과, 시트·스크롤과 선택을 복원한다. 안내 종료는 요청을 무효화하고 초기 지도에 진행 카드만 복원한다. 활동 저장소는 변경하지 않는다.

### 화면 연결 순서

| 보내는 곳 → 받는 곳 | 주고받는 값 | 화면에서의 처리 |
| --- | --- | --- |
| ③ → ① | 추천 조건, 저장 범위, 선택 지역 | ①이 제출 시각으로 마감과 요청 번호를 결정한다. |
| 백엔드 → ① → ② | 응답 배열, 두 상태 표시, 남은 마감 | ②가 ④의 시간 판정을 사용한 뒤 공개할 장소와 순서를 반환한다. |
| ② → ① → ③ | 선택한 장소와 현재 묶음, 공개 ID와 복귀 정보 | 절약 대안 비교에는 아직 펼치지 않은 유효 결과도 포함한다. 대안을 열면 해당 장소도 공개로 처리한다. |
| ④ → ③ → ① | 실행별 시간 판정, 저장 결과와 알림 상태 | 카드에는 저장된 종료와 예약 시각을 각각 표시한다. 저장 전 임시 값은 반영하지 않는다. |
| ③ → ② | 월간 집계와 표시할 월 | 기록 수정·삭제 뒤 같은 월을 다시 조회해 요약을 갱신한다. |

## 시간과 활동 실행

활동 종류를 식별하는 `activityID`와 사용자가 한 번 결정한 활동을 식별하는 `executionID`를 구분한다. 다음 이름은 담당별 신규 연결 기준이다. ④가 시간을 계산하고 ③이 기록하며 ①은 이를 화면에 반영한다.

| 소유 | 자료형 | 값과 의미 |
| --- | --- | --- |
| ④ | `ActivityTiming` | `departureAt: Date`, `walkingSeconds: Int`, `activitySeconds: Int`, `earliestArrivalAt: Date?`, `latestArrivalAt: Date`, `deadline: Date` 입력. `arrivalAt`, `endAt`, `remainingSeconds`, `violation`(없음·개장 전·입장 초과·마감 초과)을 제공한다. |
| ③ | `ActivityExecution` | `executionID: UUID`, `placeID`·`activityID`·장소명·활동명·유형, 목적지 좌표, 예상 1인 원화, `decidedAt: Date`, 출발 기준과 `ActivityTiming`, 진행 상태, 알림 선택·시각·예약 ID·예약 결과를 보관한다. |
| ④ | `ActivityReminder` | `mode`는 `end`, `tenBefore`, `fiveBefore`, `deadlineFiveBefore`, `custom`, `off`. `fireAt: Date?`, `identifier: String`은 `routus.activity.` 뒤에 실행 UUID를 붙인다. 알림 데이터에 `executionID`를 담는다. |
| ④ | `ReminderStatus` | `off`·`denied`·`scheduled`·`failed`·`elapsed`는 각각 끔·거부·예약 성공·실패·시각 경과. 시각 경과가 전달이나 완료를 보장하지 않는다. |
| ③ | `ActivityCompletion` | 실행 ID, `completedAt: Date`, `actualMinutes: Int`(1~180), `actualCostKRW: Int?`(0 이상), `rating`(`good` 또는 `normal`). 완료는 실행 ID당 한 번이다. |
| ③ → ② | `MonthlySummary` | 서울 기준 월, 완료 횟수·합산 분·반올림 평균 분, 지출 입력 수·원화 합계·무료 횟수, 첫 방문 수, 유형별 횟수. 입력 수 0을 지출 0원과 구분한다. |

```swift
// 신규 연결 이름과 매개변수를 공유하는 선언 예시
@MainActor
protocol ActivityStore {
  func activeExecution() throws -> ActivityExecution?
  func replace(_ execution: ActivityExecution, replacing previousID: UUID?) throws
  func update(_ execution: ActivityExecution) throws
  func complete(_ completion: ActivityCompletion) throws
  func cancel(executionID: UUID) throws
  func monthlySummary(containing date: Date) throws -> MonthlySummary
}

protocol ActivityNotificationService {
  func schedule(_ reminder: ActivityReminder, executionID: UUID) async -> ReminderStatus
  func cancel(executionID: UUID) async
  func pendingIdentifiers() async -> Set<String>
}
```

- 입력 시간은 분, 계산은 초다. 도착 = 출발 + 편도 도보, 종료 = 도착 + 현장 활동, 여유 = 마감 − 종료다. 도착 하한·상한과 종료 마감은 경계를 포함한다. 종료·마감 기준 알림은 해당 시각에서 분을 빼며 직접 입력은 절대 시각이다. `현재 < 알림 ≤ 마감`을 만족해야 한다.
- 결정 버튼 시각을 고정하고 저장 직전에 현재 출발 가능 여부와 알림 시각을 재검사한다. 활동 교체는 이전 ID 일치 확인 후 하나의 저장 작업으로 처리한다. 저장 성공 → 이전 예약 취소 → 새 예약 → 결과 반영 순이다. 실패·거부 시 활동은 유지하고 실패만 재시도를 제공한다. 완료·취소 저장 후 해당 예약을 취소한다.
- `update`와 비동기 예약 결과는 현재 실행 ID와 최신 변경 요청이 맞을 때만 반영한다. 앱 시작 시 오래된 예약을 제거하고 미래 예약 누락은 재시도를 제안한다. 활동 기록 원본과 위치 이력은 서버와 Gemini에 전달하지 않는다. 현재 검색 기준 좌표는 검색·날씨·경로 조회에만 사용한다. Gemini에는 정확한 좌표를 보내지 않는다.

## HTTP 요청과 응답

`POST /places/search`의 공통 키는 `mode`와 `center.latitude/longitude`입니다. `keyword` 모드는 문자열 `keyword`와 적용된 `filters`를 전송합니다. `conditions`에는 `filters`와 입력된 경우만 `keyword`를 보냅니다. `nearby`에는 `mode`와 검색 기준 좌표인 `center`만 보냅니다. 서버는 `nearby` 요청에 대해 기준점에서 직선거리 500m 이내인 장소를 가까운 순으로 최대 20개까지 `places`에 담아 반환합니다. 앱은 세 검색 모두 선택 지역의 좌표를 쓰며, 선택 지역이 없으면 기기에서 확인한 현재 위치를 씁니다. 아래 값은 화면과 서버 샘플을 맞추기 위한 예입니다.

AWS의 `keyword` 검색은 전체 검색어가 `맛집`, `데이트`, `실내 놀거리` 또는 `실내놀거리`에 해당하면 장소의 분류와 태그를 확인합니다. 맛집은 음식점·식당 카테고리와 맛집 태그, 데이트는 데이트 태그, 실내 놀거리는 실내 분류와 실내 활동 태그를 적용합니다. 추천 버튼과 직접 입력은 같은 `keyword` 요청을 사용하며 거리·예산 조건도 함께 적용됩니다.

### 신규 조건 검색

기존 `conditions`의 `recommendationPreferences`에 새 전용 키가 하나라도 있으면 신규 요청이다. `availableMinutes`와 `deadline`을 함께 요구한다. `availableTime` 혼용, 잘못된 자료형·범위·활동 코드·알 수 없는 키는 400이다. `activityTypes`와 기기 선호의 코드는 `rest`, `solo`, `culture`, `date`, `food`, `walk`다. ID 배열은 중복 제거 후 적용하고 미등록 ID는 무시한다. 예산 제한 없음은 상한 생략, 무료는 숫자 0이다.

다음은 서울 2026-12-22 14:00에 동의한 사용자가 저장한 한 곳을 검사하는 고정 시각 예시다. 실제 요청은 제출 시각으로 마감을 만든다.

```json
{
  "mode": "conditions",
  "center": {
    "latitude": 37.544628,
    "longitude": 127.055983
  },
  "filters": {
    "maxDistanceMeters": 500,
    "maxBudgetKRWPerPerson": 5000
  },
  "recommendationPreferences": {
    "availableMinutes": 30,
    "deadline": "2026-12-22T14:30:00+09:00",
    "activityTypes": [
      "rest"
    ],
    "preferIndoor": true,
    "preferredActivityTypes": [
      "culture"
    ],
    "excludedPlaceIDs": [],
    "includedPlaceIDs": [
      "mock-seongsu-cafe-001"
    ]
  }
}
```

```json
{
  "places": [
    {
      "id": "mock-seongsu-cafe-001",
      "name": "온기 커피룸",
      "category": "카페",
      "latitude": 37.544601,
      "longitude": 127.055387,
      "details": {
        "priceKRWPerPerson": 4500,
        "openingHoursText": "매일 08:00~20:00"
      },
      "recommendation": {
        "activityID": "mock-seongsu-cafe-001:rest:0",
        "activityType": "rest",
        "activityName": "음료 마시며 쉬기",
        "rank": 1,
        "reason": "실내에서 음료와 함께 쉴 수 있어요.",
        "walkingDurationSeconds": 300,
        "estimatedDurationSeconds": 1200,
        "totalDurationSeconds": 1500,
        "estimatedCostKRWPerPerson": 4500,
        "calculatedAt": "2026-12-22T14:00:00+09:00",
        "hoursVerified": true,
        "earliestArrivalAt": "2026-12-22T08:00:00+09:00",
        "latestArrivalAt": "2026-12-22T14:10:00+09:00"
      }
    }
  ]
}
```

장소의 `latitude`·`longitude`는 Swift `coordinate`로 묶고 `details.imageUrl`은 `imageURL`로 읽는다. 성공 배열은 서버 순서다. 상태 키가 없으면 해당 표시는 false다.

| HTTP · 본문 | 앱 처리 |
| --- | --- |
| 200 · `places` | 정상 목록 또는 정상 0건. 이미 마감이 끝났으면 시간 재설정이 우선이다. |
| 200 · `searchStatus = walking_evaluation_incomplete` | `walkingEvaluationIncomplete = true`. 검증 결과를 함께 보여주거나 0건이면 같은 마감에 재시도한다. |
| 200 · `recommendationStatus = unavailable` | `recommendationUnavailable = true`. 활동과 수치 유지, 이유만 생략. 두 상태가 동시에 올 수 있다. |
| 400 · `invalid_request` | 입력을 고친다. 같은 요청을 자동 반복하지 않는다. |
| 503 · `walking_route_unavailable` | 통과 0건이며 경로 조회 실패가 한 건 이상이다. 미평가도 있으면 실패가 우선이다. |
| 503 · `place_data_unavailable` | 장소 자료 오류. 경로 오류와 구분해 재시도한다. |
| 통신·해석 실패 | 같은 지역의 이전 결과에만 이전 표시를 붙이고 재시도한다. 취소·오래된 응답은 버린다. |

오류 본문은 `error.code`와 `error.message`다. [응답 10종](recommendation-cases.json)의 `cases[].status`는 HTTP 코드, `body`만 앱이 읽을 응답이다. `clock`은 고정 검증 시각이다.

### 이전 요청 호환

신규 전용 키 없이 기존 `availableTime`(`30_minutes`, `one_hour`, `two_hours_or_more`) 또는 `activityTypes`만 보내거나 추천 조건을 생략한 경우 기존 처리·응답을 유지한다. 이전 방식에서 두 번의 AI 503 이후 추천 객체가 생략된 장소만 일반 상세로 연다. 기존 502·504 `recommendation_unavailable` 처리를 신규 AI 실패와 섞지 않는다. [서버 검증 순서](backend-ios-network.md)를 먼저 통과한 뒤 앱 요청을 전환한다.

<a id="detail-contract"></a>
## 추천 상세 설명 계약 · PR 5~6

기존 `POST /places/search`의 순위·짧은 이유와 [목록 예시 10종](recommendation-cases.json)을 유지한다. 분 단위 검색의 정상·대체 결과 최상위에서 선택 필드 `detailContext`를 읽는다. 요약이나 서명이 없거나 형식이 잘못되면 기본 목록만 사용한다. 이 값은 검색 응답에만 두며 장소와 즐겨찾기에 저장하지 않는다. 예시의 요약·서명은 실제 호출에 사용할 수 없는 표시용 값이다.

### 검색 요약과 상세 요청

`POST /recommendations/detail`에 앱이 받은 `detailContext`를 그대로 복사한다. 대상과 숨긴 장소는 별도로 보낸다.

```json
{
  "detailContext": {"summary": "encoded-search-summary", "signature": "example-signature"},
  "placeID": "mock-seongsu-park-003",
  "activityID": "mock-seongsu-park-003:rest:1",
  "hiddenPlaceIDs": [],
  "allowPersonalization": true
}
```

- `summary`는 서버가 만든 문자열이다. 검색 식별자·시각·마감, 이번 조건, 검색 당시 강우 여부(선택), 최종 최대 10곳의 순위·장소·활동 조합, 도보·현장 초, 1인 비용, 입장 가능 구간과 비교에 필요한 특성을 담는다. 원본 위치 이력·정확한 좌표·활동 기록은 제외한다.
- 서명은 문자열 변경 여부를 확인하며 내용을 숨기지 않는다. 앱은 요약을 다시 조립하지 않는다. 서버만 비밀키를 보관한다. 로그에는 키·요약·서명 원문을 남기지 않는다. 설정 누락 시 목록은 반환하고 요약은 생략한다.
- 서버는 서명과 형식 → 선택 조합과 숨김 ID의 소속 → 마감·도착 구간을 확인한다. 현재 시각에 도보 초를 더한 도착이 허용 구간 안이고 활동까지 마감 내에 끝나야 한다. 생성 후에도 재검사한다. 숨긴 대상은 선택할 수 없다.
- 요청은 근거를 추가할 수 없다. `allowPersonalization`은 검색 당시 동의로 포함된 양수 선호 상위 두 유형의 사용을 다시 제한한다. 생략·철회 시 개인화를 끈다. 이번 검색의 명시적 활동·실내 선호는 별개다. `isRaining`이 없으면 날씨 설명을 생략하고 false만으로 맑음이나 기온을 추정하지 않는다.

### 서버 발급과 검증 · PR 6

- `issue_detail_context`는 최종 검사를 마친 1~10곳만 목록 순서로 담는다. 같은 입력으로 다시 검색해도 새로운 `searchID`를 만든다. `summary`는 버전 1의 JSON 문자열이다. 서버는 이 문자열의 UTF-8 바이트를 대상으로 HMAC-SHA256을 계산해 소문자 16진수 `signature`를 발급한다. 앱에서 문자열을 파싱해 재직렬화하지 않는다.
- 선택한 활동 유형, 실내 선호, 입력 분, 최초 마감과 검색 시각을 포함한다. 거리·예산 상한, 동의한 선호 유형, 강우 정보는 있는 경우만 포함한다. 자유 입력 검색어, 원본 포함·제외 목록, 정확한 좌표, 상세 주소, 원본 취향 기록은 포함하지 않는다.
- [Lambda 설정](backend-demo.md#2-lambda-설정과-코드-배포)이 없거나 요약이 64 KiB를 넘으면 `detailContext`만 생략한다. 키와 서명 원문은 테스트 결과나 로그에 포함하지 않는다.
- PR 7의 상세 처리에서는 생성 직전과 직후에 `verify_detail_request(request, now)`를 호출한다. `now`는 시간대가 있는 서버 시각이다. 반환값의 `selected`는 선택한 활동이고 `candidates`는 숨김·만료·자기 자신을 제외한 비교 대상이다. 동의가 없으면 `preferredActivityTypes`를 제거한다.
- 잘못된 요청은 `ValueError`(400), 선택 만료는 `DetailExpired`(410), 서버 서명 설정 누락은 `DetailUnavailable`(503)으로 구분한다. HTTP 변환은 PR 7에서 수행한다.

### 성공 응답 예시 · HTTP 200

```json
{
  "placeID": "mock-seongsu-park-003",
  "activityID": "mock-seongsu-park-003:rest:1",
  "reason": "걸어서 3분 안에 도착해 25분을 온전히 쉬는 데 쓸 수 있어요.",
  "steps": [
    {"minutes": 5, "text": "쉴 자리를 찾아보세요."},
    {"minutes": 15, "text": "주변을 둘러보며 쉬어 보세요."},
    {"minutes": 5, "text": "소지품을 챙기고 다음 일정을 준비하세요."}
  ],
  "personalization": "선호한 휴식 활동에 맞춰 이동보다 쉬는 시간에 집중했어요.",
  "comparisons": [],
  "keywords": ["야외", "무료", "휴식"]
}
```

- `steps`는 양의 정수 분으로 구성하며 합계 × 60이 확정된 현장 초와 같아야 한다. 앱이 갱신하는 남은 시간과 여유 시간은 생성 문구에 넣지 않는다. AI는 순위·비용·이동 시간·활동을 수정할 수 없다.
- `personalization`은 근거가 없으면 생략한다. `comparisons`는 서로 다른 유효 대안 0~2곳이다. 각 항목은 `placeID`, `activityID`, `advantage`(선택한 활동의 장점), `tradeoff`(대안에 비해 아쉬운 점)를 갖는다. 다른 후보 언급은 이 배열에만 둔다. 근거 없는 영업·혼잡·좌석 정보는 생성하지 않는다.

### 상세 샘플 10종

[상세 예시](recommendation-detail-cases.json)의 `searchCaseID`로 [기존 목록](recommendation-cases.json)의 같은 ID를 찾는다. `request`는 앱이 보낼 JSON이고 `status`와 `body`는 그 요청에 대한 HTTP 상태와 응답이다. 사례의 `isRaining`은 검색 당시 날씨를 설명하는 예시용 값이다. 상세 요청에 별도로 넣지 않는다.

| 사례 ID | 확인할 결과 |
| --- | --- |
| `normal` | 1위 카페에서 20분 동안 할 활동을 제안하고 4위와 비교한다. |
| `noPersonalization` | 동의 필드를 생략하면 개인화 문구가 없다. |
| `noComparison` | 4위 활동의 25분을 5분, 15분, 5분으로 나누고 비교는 비워 둔다. |
| `twoComparisons` | 4위와 2위 각각에 대한 장점과 아쉬운 점을 제공한다. |
| `noWeather` | 강우 정보가 없으면 날씨를 언급하지 않는다. |
| `fallback` | 목록에 짧은 이유가 없는 대체 추천도 상세 설명을 받을 수 있다. |
| `unavailable` | 503 · `detail_unavailable` · 상세 생성만 다시 시도할 수 있다. |
| `expired` | 410 · `activity_expired` · 선택한 활동이 만료됐다. |
| `comparisonRemoved` | 두 곳 중 4위를 숨긴 뒤 2위 비교만 남은 기대 결과다. 재호출을 요구하지 않는다. |
| `invalid` | 400 · `invalid_request` · 서로 다른 장소와 활동의 조합을 거부한다. |

```swift
let sample = try SampleRecommendationDetailService(caseID: "normal")
let detail = try await sample.detail(sample.request)
```

저장소 루트에서 `bash Tests/WalkingGuidance/run.sh`를 실행하면 문서와 앱의 JSON이 일치하는지 비교하고 전체 사례를 검사한다. 샘플은 지정한 요청에만 응답하며 실제 네트워크 호출이나 서명 검증은 하지 않는다.

### Swift 연결과 오류

`RecommendationDetailContext?`, `RecommendationDetailRequest`, `RecommendationDetail`과 `RecommendationDetailService.detail(_:) async throws -> RecommendationDetail`을 별도로 둔다. 이전 검색·저장 장소도 읽을 수 있어야 한다. 로딩은 화면 상태다.

| 결과 | 앱 처리 |
| --- | --- |
| 400 형식·서명·조합 오류 | 응답을 적용하지 않고 기본 정보를 유지한다. 같은 잘못된 요청을 반복하지 않는다. |
| 410 선택 활동 만료 | 결정 가능 여부를 갱신하고 [만료 흐름](screens.md#detail-ui)을 따른다. 비교 대상만 만료되면 해당 비교만 제거한다. |
| 일시적 통신 실패·5xx·생성 검증 실패 | 목록 상태는 보존한다. 실패를 저장하지 않고 해당 설명만 다시 요청할 수 있게 한다. |
| 취소·결과 교체 | 늦게 온 응답을 버린다. 새 결과에 이전 오류도 표시하지 않는다. |

현재 검색 식별자와 장소·활동 ID를 묶어 같은 요청을 한 번만 실행한다. 성공만 메모리에 보관한다. 표시 직전과 복귀 시 비교 대상·동의·시간을 재검사한다. 동의 철회 시 개인화된 설명과 진행 중 응답을 폐기한다. 새 검색은 같은 조건이어도 저장소를 비운다. 더보기와 단순 복귀는 유지한다.

## 담당자별 스펙

- [백엔드·iOS 네트워크 작업 스펙](backend-ios-network.md)
- [① 메인 지도·앱 통합 작업 스펙](main-map-integration.md)
- [② 검색·지역 선택·공통 결과 시트 작업 스펙](search-region-results.md)
- [③ 추천·즐겨찾기 작업 스펙](recommendations-favorites.md)
- [④ 장소 상세·도보 길찾기 작업 스펙](place-detail-walking-route.md)
- [병렬 작업과 검증](integration.md)

## 이동 수단별 경로 조회

`POST /routes/search`에 JSON을 보낸다. `mode`는 도보 `walking`, 자전거 `bicycle`, 자동차 `driving`, 대중교통 `transit` 중 하나다. 출발지와 목적지는 위도 -90~90도, 경도 -180~180도의 숫자를 각각 보낸다. 아래 좌표와 수치는 형식 설명용이다.

```json
{
  "mode": "walking",
  "origin": {"latitude": 37, "longitude": 127},
  "destination": {"latitude": 37.002, "longitude": 127.003}
}
```

HTTP 200이면 `routes` 배열에 도보·자전거·자동차는 한 건, 대중교통은 한 건 이상의 유효 후보를 반환한다. 거리 단위는 미터, 시간 단위는 초다.

```json
{
  "routes": [
    {
      "mode": "walking",
      "distanceMeters": 240,
      "expectedTravelTimeSeconds": 180,
      "coordinates": [[127, 37], [127, 37.001], [127.003, 37.002]],
      "guidance": [{"coordinateIndex": 1, "text": "직진"}]
    }
  ]
}
```

- `coordinates`는 **경도, 위도 순서**로 최소 두 점이다. 도보와 자전거의 경우 Lambda가 [카카오맵 경로 응답](https://developers.kakao.com/docs/ko/kakaomap/rest-api)의 구간을 순서대로 연결하고 연속 중복 좌표만 합친다.
- `guidance`는 구간 첫 좌표의 안내다. `coordinateIndex`는 합친 배열에서 0부터 센 위치다. 같은 위치에 안내가 겹치면 뒤쪽 구간의 안내를 사용한다. 안내가 없으면 빈 배열이다.
- iOS는 이동 수단, 좌표와 안내 순번을 검증해 `WalkingRoute`로 변환한다. 응답을 해석하지 못하면 기존 오류 흐름을 사용한다.

| HTTP | 오류 코드 | 의미 |
| --- | --- | --- |
| 400 | `invalid_request` | 이동 수단이나 좌표 형식 오류 |
| 405 | `method_not_allowed` | Lambda에 POST 이외의 요청 전달 |
| 422 | `no_route` / `route_too_far` | 동일 지점 또는 경로 없음 / 거리 초과 |
| 429 | `rate_limited` | 호출 한도 초과 |
| 502 | `route_unavailable` | 외부 통신 실패, 시간 초과 또는 도보·자전거 응답 형식 오류 |
| 502 | `invalid_route_response` | 자동차·대중교통 응답 형식 오류. 앱은 `ServiceError.decoding`으로 처리 |
| 503 | `unauthorized` / `service_disabled` | 서버 인증 또는 사용 권한 확인 필요 |

### 자동차 미리보기

위 요청의 `mode`를 `driving`으로 바꾼다. 아래는 [자동차 공통 검사 예시](../../Tests/WalkingGuidance/driving-route.json)다.

```json
{
  "routes": [
    {
      "mode": "driving",
      "distanceMeters": 550,
      "expectedTravelTimeSeconds": 120,
      "coordinates": [[127, 37.0001], [127, 37.003], [127.003, 37.0021]],
      "guidance": [],
      "driving": {
        "toll": 0,
        "taxi": 4500,
        "guides": [
          {"distance": 315, "guidance": "우회전"},
          {"distance": 235, "guidance": "목적지"}
        ]
      }
    }
  ]
}
```

- Lambda는 `origin`과 `destination`을 각각 경도, 위도 순서로 전달하고 `summary=false`로 상세 도로 정보를 요청한다. `result_code`가 0인 첫 경로를 사용한다.
- `sections[].roads[].vertexes`의 경도와 위도를 두 개씩 묶는다. 연속 중복만 제거하고 우회 도로와 다시 방문한 지점을 유지한다. 좌표가 홀수 개이거나 허용 범위를 벗어나면 `invalid_route_response`를 반환한다.
- 성공한 경로가 없거나 도로가 없거나 유효한 점이 두 개 미만이면 `no_route`를 반환한다. 직선으로 대체하지 않는다.
- 자동차는 `guidance`를 빈 배열로 보내고 `driving.guides`에 구간별 거리(미터)와 안내 문구를 도로 순서대로 제공한다. 안내가 없으면 빈 배열이다. 도보와 자전거에는 `driving` 필드가 없다.
- `driving.toll`은 통행료, `driving.taxi`는 예상 택시비이며 단위는 원이다. 제공되지 않은 값은 생략한다. 앱에서 통행료 0원과 정보 누락을 구분한다.

### 대중교통 미리보기

위 요청의 `mode`를 `transit`으로 바꾼다. [지하철과 혼합 경로 응답 예시](../../Tests/WalkingGuidance/transit-route.json)는 Lambda와 iOS 검사에서 함께 사용한다.

- 각 후보의 `distanceMeters`와 `expectedTravelTimeSeconds`는 제공자의 전체 거리와 시간이다. `coordinates`는 각 구간을 이어 붙이고 연속 중복만 제거한다. `guidance`는 빈 배열이며 자동차 정보는 보내지 않는다.
- `transit.transfers`는 제공자가 계산한 환승 횟수다. `transit.fare`는 원 단위의 `min`, `max`다. 단일 요금은 두 값이 같고 0원도 표시한다. 단일 요금과 범위가 모두 유효하지 않으면 요금을 생략한다.
- `transit.steps`는 순서대로 이동하는 구간이다. 각 구간은 `kind`(BUS, SUBWAY, WALKING), `distance`(미터), `time`(초), `guidance`(문구), `stops`(정류장 이름 배열), `vehicles`(노선명 배열)를 포함한다. 문구와 이름이 없으면 빈 문자열과 빈 배열을 사용한다.
- Lambda는 모든 구간의 좌표를 검사한다. 중간 구간이 누락되면 해당 후보를 통째로 제외한다. 전체 좌표가 두 점 미만이거나 도보만 있는 후보도 제외한다. 서버와 앱 모두 남은 후보의 상대 순서를 보존한다.
- 카카오가 경로 없음 상태 또는 정상 빈 배열을 반환하면 422 `no_route`다. 응답 구조가 잘못되거나 모든 후보가 손상되면 502 `invalid_route_response`다.

## 지역 검색과 좌표 주소 조회

두 경로는 장소 검색과 같은 API Gateway에 JSON을 POST한다. 앱은 검색어나 좌표만 보내고 Lambda가 [카카오 로컬 API](https://developers.kakao.com/docs/ko/local/dev-guide)를 호출한다. S3 데이터, 날씨, 도보 경로 및 Gemini는 조회하지 않는다. 아래 응답의 ID와 좌표는 형식 설명용 예시다.

### POST /regions/search

지역 직접 선택과 길찾기에서는 `{"query":"성수역"}`을 보낸다. 앞뒤 공백을 제거한 1~200자 문자열을 허용한다. 앱은 공백뿐인 입력을 전송하지 않는다.

```json
{
  "regions": [
    {
      "id": "station-123",
      "name": "성수역",
      "center": {"latitude": 37.54444, "longitude": 127.05611},
      "subtitle": "서울 성동구 성수동2가"
    }
  ]
}
```

- 기본 모드 `regions`는 카카오 지하철역 키워드 검색(`SW8`)과 주소 검색을 동시에 최대 10개씩 요청한다. 역을 먼저 배치하고 동일 ID는 첫 항목만 유지한다.
- 역 ID는 `station-{카카오 ID}`, 주소 ID는 `address-{원본 경도 문자열}-{원본 위도 문자열}`이다. 주소는 마지막 단어를 이름으로, 앞부분을 보조 설명으로 쓴다. 보조 설명은 없으면 null이다.
- 한쪽만 실패하면 성공한 쪽의 목록을 유지한다. 정상 0건은 HTTP 200과 `{"regions":[]}`이다. 양쪽 모두 실패하면 오류로 처리한다.
- 상세 미니 지도에서 장소 좌표를 쓸 수 없을 때만 `{"mode":"exact","query":"서울 성동구 성수동2가"}`를 보낸다. 역 조회 없이 주소 한 건을 정확 일치로 검색한다. 응답 예시는 `{"center":{"latitude":37.54,"longitude":127.05},"hasSpecificAddress":false}`다. 도로명·지번 상세 주소일 때만 true다. 찾지 못하면 center는 null이다.

### POST /locations/address

```json
{"kind":"region","latitude":37.54444,"longitude":127.05611}
```

위도는 -90~90, 경도는 -180~180의 숫자다. 카카오에 전달할 때 x는 경도, y는 위도다. 한 요청에 필요한 변환 한 번만 수행한다.

| kind | 사용 위치 | 표시 규칙 |
| --- | --- | --- |
| `region` | 현재 위치 출발지 | 법정동을 우선하고 없으면 첫 유효 지역을 쓴다. 서울특별시는 서울로 줄인다. |
| `street` | 주소가 없는 장소 | 첫 결과의 도로명을 우선하고 비어 있으면 지번을 쓴다. |

성공 예시는 `{"address":"서울 성동구 성수동2가"}`다. 정상적으로 조회했지만 주소가 없으면 `{"address":null}`이다. 도로명 보완에 실패해도 선택한 장소와 좌표를 유지한다.

### 공통 오류

오류 본문은 `{"error":{"code":"invalid_request","message":"조회 조건을 확인해 주세요."}}` 형태다.

| HTTP | 코드 | 처리 |
| --- | --- | --- |
| 400 | `invalid_request` | 검색어, 모드, 주소 종류와 좌표 형식을 확인한다. |
| 405 | `method_not_allowed` | Lambda에 전달된 요청 메서드를 확인한다. |
| 429 | `rate_limited` | 카카오 호출 한도를 확인한다. |
| 502 | `local_unavailable`, `unauthorized`, `service_disabled` | 카카오 응답, 인증 또는 서비스 활성화 상태를 확인한다. |
| 503 | `unauthorized` | Lambda의 카카오 REST 키 설정을 확인한다. |
