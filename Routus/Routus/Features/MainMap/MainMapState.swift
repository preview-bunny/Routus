import Foundation

// MARK: - 지도 카메라

/// 지도 중심과 확대 정도. `zoomLevel`이 클수록 더 확대된 상태다.
nonisolated struct MapCamera: Equatable, Sendable {
  static let defaultZoomLevel = 16
  /// 첫 실행에서 위치를 확인하기 전에 보여줄 기본 지역(성수역).
  static let defaultCenter = Coordinate(latitude: 37.5445, longitude: 127.0560)
  static let `default` = MapCamera(center: defaultCenter, zoomLevel: defaultZoomLevel)

  var center: Coordinate
  var zoomLevel: Int
}

// MARK: - 검색 상태

nonisolated enum SearchState: Equatable, Sendable {
  case idle
  case loading(request: PlaceSearchRequest)
  case results(mode: PlaceSearchMode, places: [Place])
  case empty(mode: PlaceSearchMode)
  case failed(request: PlaceSearchRequest, previousResults: [Place]?)
}

// MARK: - 도보 경로 상태

nonisolated enum WalkingRouteState: Equatable, Sendable {
  case idle
  case loading(origin: Coordinate, destination: Place)
  case loaded(origin: Coordinate, destination: Place, route: WalkingRoute)
  case failed(origin: Coordinate, destination: Place, message: String)
}

// MARK: - 탐색 상태 보관

/// 상세로 이동하기 직전의 탐색 상태. 상세에서 돌아오거나 안내를 종료할 때 복원한다.
nonisolated struct MapBrowsingSnapshot: Equatable, Sendable {
  var region: SearchRegion?
  var lastRequest: PlaceSearchRequest?
  var searchState: SearchState
  var camera: MapCamera
  var isSheetOpen: Bool
  var isChromeHidden: Bool
  var selectedPlaceID: String?
  var resultsScrollOffset: Double
}

// MARK: - 화면 표시용 값

/// 지도 위에 표시할 검색 상태 안내.
nonisolated enum StatusBanner: Equatable, Sendable {
  case loading
  case empty(mode: PlaceSearchMode)
  case failed(message: String, hasPreviousResults: Bool)
}
