import Foundation

/// 출발지 확인을 마친 뒤 두 상세 화면이 공통으로 전달하는 전환 정보다.
struct WalkingRouteEntry {
  /// 현재 위치에서 확인한 출발 좌표다.
  let origin: Coordinate
  /// 검색이나 즐겨찾기에서 선택한 원본 장소다.
  let destination: Place
}

/// 안내 시작 전 경로 조회에 사용한 좌표와 성공한 경로를 관리한다.
final class WalkingRoutePreview {
  /// 출발지와 도착지를 편집해도 유지할 이동 수단이다.
  private(set) var mode: RouteTransportMode = .walking
  /// 입력이 바뀌기 전까지 재사용할 출발지와 목적지다.
  private(set) var entry: WalkingRouteEntry?
  /// 경로 상세와 안내 시작에 재사용할 성공 응답이다.
  var route: WalkingRoute? {
    guard let index = self.selectedIndex, self.options.indices.contains(index) else { return nil }
    return self.options[index]
  }

  /// 같은 요청으로 받은 경로 후보들이다.
  private(set) var options: [WalkingRoute] = []
  /// 지도와 상세에서 공유할 선택 순번이다.
  private(set) var selectedIndex: Int?

  /// 화면 전환과 동시에 시작하고 첫 미리보기에서 한 번만 이어받는 요청이다.
  private var initialRequest: Task<[WalkingRoute], Error>?

  /// 길찾기를 선택한 뒤 두 좌표가 확정되면 지도 준비와 나란히 도보 조회를 시작한다.
  ///
  /// - Parameters:
  ///   - entry: 상세에서 위치 확인을 마친 출발지와 목적지다.
  ///   - service: 최초 도보 경로를 조회할 서비스다.
  func prepare(_ entry: WalkingRouteEntry, using service: RouteOptionsService) {
    guard self.mode == .walking, self.entry == nil else { return }
    self.entry = entry
    self.initialRequest = Task.detached(priority: .userInitiated) {
      try Task.checkCancellation()
      return try await service.routes(from: entry.origin, to: entry.destination.coordinate)
    }
  }

  /// 지도에 연결되기 전에 취소한 도보 조회를 정리한다.
  func cancelPreparation() {
    self.initialRequest?.cancel()
    self.initialRequest = nil
  }

  /// 현재 위치가 미리보기 출발지에서 30m 이내이면 선택한 도보 경로를 유지한다.
  ///
  /// - Parameters:
  ///   - origin: 안내 시작 시 확인한 현재 위치다.
  ///   - destination: 안내할 목적지다.
  /// - Returns: 도착 좌표가 같고 출발 위치가 가까운 도보 경로다.
  func reusableRoute(from origin: Coordinate, to destination: Place) -> WalkingRoute? {
    guard self.mode == .walking, let entry = self.entry,
      entry.destination.coordinate == destination.coordinate,
      GeoMath.distanceMeters(from: entry.origin, to: origin) <= 30 else { return nil }
    return self.route
  }

  /// 추가 조회 없이 표시할 후보를 바꾼다.
  ///
  /// - Parameter index: 현재 후보 목록의 순번이다.
  func chooseRoute(at index: Int) {
    guard self.options.indices.contains(index) else { return }
    self.selectedIndex = index
  }

  /// 두 좌표는 보존하고 이동 수단이 바뀐 경우에만 이전 경로를 지운다.
  ///
  /// - Parameter mode: 새로 선택한 이동 수단이다.
  func select(_ mode: RouteTransportMode) {
    guard self.mode != mode else { return }
    self.cancelPreparation()
    self.mode = mode
    self.options = []
    self.selectedIndex = nil
  }

  /// 직접 선택한 출발지나 목적지가 바뀌면 이전 요청을 비운다.
  func reset() {
    self.cancelPreparation()
    self.entry = nil
    self.options = []
    self.selectedIndex = nil
  }

  /// 첫 조회에서만 좌표를 확인하고 실패 후에는 같은 두 지점을 사용한다.
  ///
  /// - Parameter resolve: 현재 위치 또는 주소로 출발지와 목적지를 확정할 동작이다.
  /// - Returns: 이번 조회에 사용할 출발지와 목적지다.
  /// - Throws: 위치나 주소를 확인하지 못하거나 요청이 취소되면 오류를 전달한다.
  func resolveEntry(
    _ resolve: () async throws -> WalkingRouteEntry
  ) async throws -> WalkingRouteEntry {
    if let entry = self.entry { return entry }
    /// 위치와 주소를 모두 확인한 최초 요청이다.
    let entry = try await resolve()
    try Task.checkCancellation()
    self.entry = entry
    return entry
  }

  /// 확정한 두 지점으로 경로를 조회하고 취소되지 않은 결과만 저장한다.
  ///
  /// - Parameter service: 두 좌표 사이의 경로를 제공하는 서비스다.
  /// - Returns: 첫 추천 경로다. 대중교통은 목록 선택 전까지 지도 경로를 비운다.
  /// - Throws: 좌표가 없거나 조회가 실패 또는 취소되면 오류를 전달한다.
  func load(using service: RouteOptionsService) async throws -> WalkingRoute {
    guard let entry = self.entry else { throw ServiceError.noRoute }
    try Task.checkCancellation()
    /// 한 요청으로 받은 후보를 서버 순서대로 보관한다.
    let routes: [WalkingRoute]
    if let request = self.initialRequest {
      self.initialRequest = nil
      routes = try await withTaskCancellationHandler {
        try await request.value
      } onCancel: {
        request.cancel()
      }
    } else {
      routes = try await service.routes(from: entry.origin, to: entry.destination.coordinate)
    }
    try Task.checkCancellation()
    guard let route = routes.first else { throw ServiceError.noRoute }
    self.options = routes
    self.selectedIndex = self.mode == .transit ? nil : 0
    return route
  }
}
