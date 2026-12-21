import Foundation

// MARK: - 지도 카메라

/// 지도 중심과 확대 정도. `zoomLevel`이 클수록 더 확대된 상태다.
nonisolated struct MapCamera: Equatable, Sendable {
  /// 지도의 기본 확대 수준이다.
  static let defaultZoomLevel = 16
  /// 도보 미리보기와 기존 경로 조회에 사용하는 기본 기준점이다.
  static let defaultCenter = Coordinate(latitude: 37.5445, longitude: 127.0560)
  /// 위치를 확인하기 전에 쓰는 기본 지도 카메라다.
  static let `default` = MapCamera(
    center: Coordinate(latitude: 37.544628, longitude: 127.055983),
    zoomLevel: defaultZoomLevel
  )

  /// 카메라가 바라보는 지도 중심 좌표다.
  var center: Coordinate
  /// 지도 확대 수준. 클수록 더 확대된 상태다.
  var zoomLevel: Int
  /// 북쪽 기준 시계 방향으로 잰 지도 각도(라디안)다.
  var rotation: Double = 0
}

// MARK: - 검색 상태

/// 장소 검색의 진행 상태를 나타낸다.
nonisolated enum SearchState: Equatable, Sendable {
  /// 아직 검색하지 않은 상태다.
  case idle
  /// 검색 요청을 보내고 응답을 기다리는 상태다.
  case loading(request: PlaceSearchRequest)
  /// 검색이 성공해 장소와 추천 생성 상태를 표시할 수 있는 상태다.
  case results(mode: PlaceSearchMode, response: PlaceSearchResponse)
  /// 검색이 성공했지만 결과가 없는 상태다.
  case empty(mode: PlaceSearchMode)
  /// 도보 평가를 완료한 후보 중에는 조건을 통과한 장소가 없는 상태다.
  case walkingEvaluationIncomplete
  /// 검색이 실패한 이유와 같은 지역의 이전 결과를 보관하는 상태다.
  case failed(
    request: PlaceSearchRequest,
    previousResults: [Place]?,
    walkingRouteUnavailable: Bool
  )
}

// MARK: - 도보 경로 상태

/// 도보 길찾기의 진행 상태를 나타낸다.
nonisolated enum WalkingRouteState: Equatable, Sendable {
  /// 길찾기를 하지 않는 상태다.
  case idle
  /// 도보 경로를 조회하는 중인 상태다.
  case loading(origin: Coordinate, destination: Place)
  /// 도보 경로를 받아 지도에 표시하는 상태다.
  case loaded(origin: Coordinate, destination: Place, route: WalkingRoute)
  /// 도보 경로 조회가 실패한 상태다.
  case failed(origin: Coordinate, destination: Place)

  /// 내 위치 보기와 전체 경로에서 공통으로 유지하고 안내 종료 시 제거할 경로다.
  var mapPath: MapRoutePath? {
    switch self {
    case .idle:
      return nil
    case let .loading(origin, destination), let .failed(origin, destination):
      return MapRoutePath(origin: origin, destination: destination.coordinate, points: nil)
    case let .loaded(origin, destination, route):
      return MapRoutePath(
        origin: origin,
        destination: destination.coordinate,
        points: route.coordinates
      )
    }
  }
}

// MARK: - 탐색 상태 보관

/// 상세로 이동하기 직전의 탐색 상태. 상세에서 돌아오거나 안내를 종료할 때 복원한다.
nonisolated struct MapBrowsingSnapshot: Equatable, Sendable {
  /// 상세 진입 전의 검색 기준 지역이다.
  var region: SearchRegion?
  /// 상세 진입 전에 마지막으로 보낸 검색 요청이다.
  var lastRequest: PlaceSearchRequest?
  /// 상세 진입 전의 검색 상태와 결과다.
  var searchState: SearchState
  /// 상세 진입 전의 지도 중심과 확대 수준이다.
  var camera: MapCamera
  /// 상세 진입 전에 결과 시트가 열려 있었는지 나타낸다.
  var isSheetOpen: Bool
  /// 상세 진입 전에 지도만 보기였는지 나타낸다.
  var isChromeHidden: Bool
  /// 상세 진입 전에 선택돼 있던 장소 ID다.
  var selectedPlaceID: String?
  /// 상세 진입 전의 결과 목록 스크롤 위치다.
  var resultsScrollOffset: Double
  /// 상세 진입 전의 추천 결과 묶음이다.
  var recommendationPage: RecommendationResultsPage
  /// 현재 탐색에 고정된 마감 시각이다.
  var recommendationDeadline: Date?
}

// MARK: - 화면 표시용 값

/// 지도 위에 표시할 검색 상태 안내다.
nonisolated enum StatusBanner: Equatable, Sendable {
  /// 검색 중임을 알리는 안내다.
  case loading
  /// 추천 제출 후 경과 시간에 따라 지도에 표시하는 안내다.
  case recommendationWait(RecommendationWaitStage)
  /// 고정한 마감이 지나 시간을 다시 입력해야 한다.
  case expiredRecommendation
  /// 검색 결과가 없음을 알리는 안내다.
  case empty(mode: PlaceSearchMode)
  /// 도보 평가를 완료한 후보에서 장소를 찾지 못했음을 알리는 안내다.
  case walkingEvaluationIncomplete
  /// 도보 시간을 확인하지 못해 다시 시도할 수 있음을 알리는 안내다.
  case walkingRouteUnavailable(hasPreviousResults: Bool)
  /// 검색 실패와 이전 결과 표시 여부를 알리는 안내다.
  case failed(message: String, hasPreviousResults: Bool)
}

/// 추천 응답을 기다리는 동안 지도에 표시할 단계를 나타낸다.
nonisolated enum RecommendationWaitStage: Equatable, Sendable {
  /// 제출 즉시 돌아갈 수 있는 단계다.
  case submitted
  /// 1초부터 기준과 조건을 표시하는 단계다.
  case searching
  /// 3초부터 시간 환산 예시 한 장을 표시하는 단계다.
  case conversion
  /// 10초부터 지연 안내와 취소를 강조하는 단계다.
  case delayed
}

/// 위치 확인과 화면 전환에 걸린 시간도 최초 입력한 시간에 포함한다.
struct ActivitySearchInput {
  /// 사용자가 확정한 추천 조건이다.
  let criteria: RecommendationCriteria
  /// 재시도하거나 지역을 변경해도 연장하지 않는 시각이다.
  let deadline: Date
  /// 저장한 장소에서 시작한 경우에만 대상 ID를 유지한다.
  let includedIDs: [String]?

  /// 조건을 새로 제출할 때 한 번만 마감 시각을 계산한다.
  ///
  /// - Parameters:
  ///   - criteria: 입력 화면에서 확정한 조건이다.
  ///   - includedIDs: 저장한 장소 전체 또는 일반 검색의 nil이다.
  ///   - date: 제출 버튼을 누른 시각이다.
  /// - Returns: 남은 시간과 대상이 있는 경우의 검색 입력이다.
  static func submitted(
    criteria: RecommendationCriteria,
    includedIDs: [String]?,
    at date: Date = Date()
  ) -> Self? {
    guard
      let seconds = criteria.time?.maximumSeconds,
      includedIDs?.isEmpty != true
    else {
      return nil
    }

    /// 이전 검색과 동일하게 별도 반경이 없으면 기본 반경을 적용한다.
    var normalized = criteria
    normalized.maxDistanceMeters = criteria.maxDistanceMeters ?? SearchFilters.defaultRadiusMeters
    return Self(
      criteria: normalized,
      deadline: date.addingTimeInterval(TimeInterval(seconds)),
      includedIDs: includedIDs
    )
  }
}
