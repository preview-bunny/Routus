# Routus 공통 구현 계약

아래 형식은 5개 담당자 스펙이 공유하는 구현안입니다. 백엔드와 ①이 공통 자료형·서비스 선언과 샘플을 먼저 검토용 PR로 전달합니다. 공개 선언을 바꿀 때는 호출하는 담당자와 합의하고 이 문서·샘플·관련 호출부를 함께 갱신합니다.

## Swift 이름과 함수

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
| `RecommendationPreferences` | `availableTime: String?`, `activityTypes: [String]?`. 조건 검색에서 선택한 값만 전송. |
| `PlaceSearchResponse` | `places: [Place]`, `recommendationUnavailable: Bool`, `walkingEvaluationIncomplete: Bool`. 서버 순서, 추천 생성 여부, 도보 평가를 끝내지 못한 후보가 있는지 전달. |
| `Place` | `id: String`, `name: String`, `category: String`, `coordinate: Coordinate`, `distanceMeters: Int?`, `details: PlaceDetails?`, `recommendation: Recommendation?`. |
| `PlaceDetails` | `address: String?`, `summary: String?`, `imageURL: URL?`, `rating: Double?`, `reviewCount: Int?`, `openingHoursText: String?`, `priceKRWPerPerson: Int?`. |
| `Recommendation` | `activityName: String`, `reason: String`, `estimatedDurationSeconds: Int?`, `estimatedCostKRWPerPerson: Int?`. |
| `FavoritePlace` | `place: Place`, `recommendation: Recommendation?`. 저장할 활동은 별도 필드의 값을 사용. |
| `WalkingRoute` | `coordinates: [Coordinate]`, `distanceMeters: Int`, `expectedTravelTimeSeconds: Int`, `guidanceByIndex: [Int: String]`. 구간 시작 좌표의 순번별 안내 문구이며 기본값은 빈 사전이다. |

## 검색과 경로 상태

- 검색 상태는 `SearchState.idle`, `.loading(request:)`, `.results(mode:response:)`, `.empty(mode:)`, `.walkingEvaluationIncomplete`, `.failed(request:previousResults:walkingRouteUnavailable:)`를 기준으로 합니다. 지도와 시트는 같은 결과 배열을 사용합니다. 위치 확보 실패는 검색 요청 전 안내로 표시합니다. 최신 요청만 반영하며 재시도는 실패한 요청 값을 사용합니다.

- `WalkingRouteState`는 `.idle`, `.loading(origin:destination:)`, `.loaded(origin:destination:route:)`, `.failed(origin:destination:)`를 사용합니다. `origin`은 `Coordinate`, `destination`은 `Place`, `route`는 `WalkingRoute`입니다. 안내 종료 시 늦게 도착한 응답을 무시하고 초기 메인 지도를 표시합니다. `MapBrowsingSnapshot`은 안내를 시작하지 않고 상세에서 뒤로 갈 때만 복원합니다. 스냅샷에는 적용 지역·검색 입력, 표시 중이던 결과와 순서, 지도 중심·확대, 탐색 요소 표시 여부, 시트 열림 여부와 스크롤 위치를 보관합니다.

## HTTP 요청과 응답

`POST /places/search`의 공통 키는 `mode`와 `center.latitude/longitude`입니다. `keyword` 모드는 문자열 `keyword`와 적용된 `filters`를 전송합니다. `conditions`에는 `filters`와 입력된 경우만 `keyword`를 보냅니다. `nearby`에는 `mode`와 검색 기준 좌표인 `center`만 보냅니다. 앱은 세 검색 모두 선택 지역의 좌표를 쓰며, 선택 지역이 없으면 기기에서 확인한 현재 위치를 씁니다. 아래 값은 화면과 서버 샘플을 맞추기 위한 예입니다.

AWS의 `keyword` 검색은 전체 검색어가 `맛집`, `데이트`, `실내 놀거리` 또는 `실내놀거리`에 해당하면 장소의 분류와 태그를 확인합니다. 맛집은 음식점·식당 카테고리와 맛집 태그, 데이트는 데이트 태그, 실내 놀거리는 실내 분류와 실내 활동 태그를 적용합니다. 추천 버튼과 직접 입력은 같은 `keyword` 요청을 사용하며 거리·예산 조건도 함께 적용됩니다.

`conditions`에는 선택한 값이 있을 때만 `recommendationPreferences`를 전송합니다. `availableTime`은 `30_minutes`, `one_hour`, `two_hours_or_more` 중 하나이고, `activityTypes`는 `rest`, `date`, `solo`, `culture`, `walk`, `food` 중 선택한 코드의 배열입니다. `center`는 도보 경로의 출발점으로도 사용합니다.

```json
{
  "mode": "conditions",
  "center": {"latitude": 37.544, "longitude": 127.055},
  "filters": {"maxDistanceMeters": 500, "maxBudgetKRWPerPerson": 20000},
  "recommendationPreferences": {"availableTime": "30_minutes", "activityTypes": ["culture", "walk"]}
}
```

```json
{
  "places": [
    {
      "id": "sample-cafe-01", "name": "리프 카페", "category": "카페",
      "latitude": 37.545, "longitude": 127.056, "distanceMeters": 142,
      "recommendation": {"activityName": "커피 마시며 쉬기", "reason": "이동 거리가 짧아요."}
    }
  ]
}
```

- 응답은 장소 객체에 위도·경도 키를 두고 Swift 변환 시 `coordinate`에 모읍니다. 선택 정보는 JSON 키가 없거나 `null`일 수 있습니다. `details`와 `recommendation`의 키는 Swift 필드 이름을 따르며 URL 키는 `imageUrl`을 사용합니다.

- `recommendation.estimatedDurationSeconds`는 서버에서 확인한 현장 활동 시간(초)입니다. 도보 시간은 남은 시간 조건을 서버에서 판정할 때 사용합니다.
- 조건 검색에서 Gemini 첫 호출과 재시도가 모두 `503`이면 `200`으로 조건을 통과한 `places`와 `"recommendationStatus":"unavailable"`을 반환합니다. 각 장소의 `recommendation`은 생략합니다. 앱은 안내와 전체 장소 목록을 표시하고, 추천 활동이 없는 장소를 일반 상세로 엽니다.
- 조건을 평가한 결과가 0건이면 `200`과 `{"places":[]}`를 반환합니다. 남은 시간 조건에서 도보 조회에 실패한 후보가 있고 통과한 장소가 없으면 `503`과 `walking_route_unavailable`을 반환합니다.
- 도보 조회에 실패한 후보 없이 조회 한도나 시간 제한으로 미평가 후보가 남았고 통과한 장소가 없으면 `200`과 `{"places":[],"searchStatus":"walking_evaluation_incomplete"}`를 반환합니다. 통과한 장소가 있으면 기존 응답을 반환합니다.
- 오류 본문은 `{"error":{"code":"recommendation_unavailable","message":"추천 결과를 불러오지 못했어요."}}` 형태를 사용합니다. 앱은 통신 실패·응답 해석 실패·HTTP 오류를 검색 실패 상태로 연결합니다.

| HTTP 상태 | 오류 코드 | 발생 조건 |
| --- | --- | --- |
| `400` | `invalid_request` | 요청 모드, 좌표, 검색어, 필터 또는 추천 조건이 올바르지 않음 |
| `503` | `place_data_unavailable` | S3에서 장소 데이터를 읽거나 검증할 수 없음 |
| `503` | `walking_route_unavailable` | 도보 조회 실패가 있고 시간 조건을 통과한 장소가 없거나, 후보 조회에 필요한 카카오 REST API 키가 설정되지 않음 |
| `502` | `recommendation_unavailable` | 시간 부족으로 재시도하지 못한 503, 그 외 Gemini 호출 또는 응답 검증 실패 |
| `504` | `recommendation_unavailable` | Gemini 요청 시간 초과 |

## 담당자별 스펙

- [백엔드·iOS 네트워크 작업 스펙](backend-ios-network.md)
- [① 메인 지도·앱 통합 작업 스펙](main-map-integration.md)
- [② 검색·지역 선택·공통 결과 시트 작업 스펙](search-region-results.md)
- [③ 추천·즐겨찾기 작업 스펙](recommendations-favorites.md)
- [④ 장소 상세·도보 길찾기 작업 스펙](place-detail-walking-route.md)
