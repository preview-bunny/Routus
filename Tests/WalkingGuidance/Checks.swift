import Foundation

/// 안내 복귀 시 불필요한 검색을 검출한다.
private struct Search: PlaceSearchService {
  /// 새 검색이 발생하면 테스트를 중단한다.
  ///
  /// - Parameter request: 실행하지 않아야 할 검색이다.
  /// - Returns: 결과를 반환하기 전에 테스트가 실패한다.
  /// - Throws: 오류 전달 전에 실행을 중단한다.
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    fatalError("안내 종료 후 검색이 다시 실행됐습니다.")
  }
}

/// 경로 요청의 좌표를 기록하고 테스트가 지정한 시점에 응답한다.
private actor Routes: WalkingRouteService {
  /// 요청한 출발지와 목적지 목록이다.
  private(set) var requests: [(Coordinate, Coordinate)] = []
  /// 테스트가 응답을 전달할 때까지 보관하는 요청이다.
  private var pending: CheckedContinuation<WalkingRoute, Error>?

  /// 취소 이후에도 응답할 수 있는 경로 조회를 흉내 낸다.
  ///
  /// - Parameters:
  ///   - origin: 출발 좌표다.
  ///   - destination: 도착 좌표다.
  /// - Returns: 테스트가 전달한 경로다.
  /// - Throws: 테스트가 실패 응답을 전달하면 해당 오류를 던진다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    self.requests.append((origin, destination))
    return try await withCheckedThrowingContinuation { self.pending = $0 }
  }

  /// 요청을 수신한 뒤 응답을 보낸다.
  ///
  /// - Parameter result: 성공한 경로 또는 조회 오류다.
  func respond(_ result: Result<WalkingRoute, Error>) async {
    /// 요청이 발생하지 않는 경우 테스트를 종료할 시각이다.
    let deadline = Date().addingTimeInterval(3)
    while self.pending == nil {
      precondition(Date() < deadline, "경로 요청이 없습니다.")
      await Task.yield()
    }
    self.pending?.resume(with: result)
    self.pending = nil
  }
}

/// 위치 센서 대신 테스트 좌표를 전달한다.
private final class Tracker: WalkingLocationTracking {
  /// 추적 중일 때만 존재하는 위치 수신 함수다.
  var send: ((Result<WalkingFix, LocationError>) -> Void)?

  /// 위치 전달을 시작한다.
  ///
  /// - Parameter receive: 모의 위치를 받을 함수다.
  func start(_ receive: @escaping (Result<WalkingFix, LocationError>) -> Void) {
    self.send = receive
  }

  /// 위치 전달을 중단한다.
  func stop() {
    self.send = nil
  }
}

/// 도보 안내의 상태 전환을 기기와 네트워크 없이 검증한다.
@main
private struct Checks {
  /// 경로의 직진 거리와 회전 순서가 실제 이동에 따라 줄어드는지 확인한다.
  static func checkTurns() {
    /// 북쪽으로 출발하는 좌표다.
    let start = Coordinate(latitude: 37, longitude: 127)
    /// 약 111미터 뒤 오른쪽으로 도는 지점이다.
    let right = Coordinate(latitude: 37.001, longitude: 127)
    /// 동쪽으로 약 89미터 이동한 뒤 왼쪽으로 도는 지점이다.
    let left = Coordinate(latitude: 37.001, longitude: 127.001)
    /// 마지막으로 북쪽으로 진행해 만날 도착점이다.
    let end = Coordinate(latitude: 37.002, longitude: 127.001)
    /// 지도에 표시할 직각 회전 경로다.
    var route = WalkingRoute(
      coordinates: [start, right, left, end],
      distanceMeters: 311,
      expectedTravelTimeSeconds: 230
    )
    /// 이동과 함께 바뀌는 안내 상태다.
    var progress = WalkingRouteProgress(route: route, destination: end)
    precondition(progress.upcoming.map(\.direction) == [.right, .left, .destination])
    precondition(progress.upcoming.map(\.meters) == [111, 89, 111])
    /// 처음과 다음 회전 사이의 거리는 달라지지 않아야 한다.
    let halfway = Coordinate(latitude: 37.0005, longitude: 127)
    progress.update(at: halfway, accuracy: 5, date: Date())
    precondition(progress.upcoming.map(\.meters) == [56, 89, 111])
    progress.update(at: right, accuracy: 5, date: Date())
    precondition(progress.upcoming.first?.title == "지금 우회전")
    /// 오른쪽으로 44미터 걸은 뒤에는 다음 좌회전이 맨 앞이어야 한다.
    let east = Coordinate(latitude: 37.001, longitude: 127.0005)
    progress.update(at: east, accuracy: 5, date: Date())
    precondition(progress.upcoming.map(\.direction) == [.left, .destination])
    precondition(progress.upcoming.first?.meters == 44)
    progress.update(at: end, accuracy: 5, date: Date())
    precondition(progress.upcoming.first?.direction == .destination)
    progress.update(at: end, accuracy: 5, date: Date().addingTimeInterval(3))
    precondition(progress.upcoming.isEmpty && progress.hasArrived)

    route.guidanceByIndex = [0: "역 출구까지 직진", 1: "횡단보도에서 좌회전"]
    progress = WalkingRouteProgress(route: route, destination: end)
    precondition(progress.upcoming.first?.direction == .left)
    precondition(progress.upcoming.first?.detail == "횡단보도에서 좌회전")
    precondition(progress.upcoming.first?.meters == 111)
  }

  /// 동서남북과 대각선 방향 모두에서 도착지가 출발지보다 위에 오는지 확인한다.
  static func checkViewport() {
    /// 모든 방향에서 공유하는 출발지다.
    let origin = Coordinate(latitude: 37, longitude: 127)
    for dx in -1...1 {
      for dy in -1...1 where dx != 0 || dy != 0 {
        /// 출발지를 기준으로 여덟 방향에 놓인 목적지 중 하나다.
        let end = Coordinate(
          latitude: origin.latitude + Double(dy) * 0.001,
          longitude: origin.longitude + Double(dx) * 0.001
        )
        /// 상단 안내와 하단 패널을 포함한 회전 범위다.
        let viewport = WalkingViewport(
          origin: origin,
          destination: end,
          points: [origin, end],
          size: CGSize(width: 390, height: 844),
          top: 230,
          bottom: 290,
          side: 56
        )
        /// 위도 간격으로 환산한 동서 거리다.
        let east = (end.longitude - origin.longitude) * cos(origin.latitude * .pi / 180)
        /// 출발지에서 목적지까지의 위도 차이다.
        let north = end.latitude - origin.latitude
        precondition(east * sin(viewport.rotation) + north * cos(viewport.rotation) > 0)
        precondition(abs(east * cos(viewport.rotation) - north * sin(viewport.rotation)) < 1e-9)
      }
    }
  }

  /// 미리보기부터 도착, 안내 종료, 재시도와 지연 응답까지 검증한다.
  static func main() async {
    self.checkTurns()
    self.checkViewport()
    /// 가상의 출발 좌표다.
    let start = Coordinate(latitude: 37, longitude: 127)
    /// 출발지와 목적지 사이의 중간 지점이다.
    let mid = Coordinate(latitude: 37.001, longitude: 127)
    /// 목적지 좌표다.
    let end = Coordinate(latitude: 37.002, longitude: 127)
    /// 안내할 장소다.
    let place = Place(
      id: "A",
      name: "도착",
      category: "",
      coordinate: end,
      distanceMeters: nil,
      details: nil,
      recommendation: nil
    )
    /// 중복 좌표와 긴 직선 구간을 포함하는 경로다.
    let route = WalkingRoute(
      coordinates: [start, start, end],
      distanceMeters: 240,
      expectedTravelTimeSeconds: 180
    )
    /// 센서 역할을 대신하는 서비스다.
    let tracker = Tracker()
    /// 요청을 기록하는 경로 서비스다.
    let routes = Routes()
    /// 검증할 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: routes,
      tracker: tracker
    )
    /// 모의 측정의 기준 시각이다.
    let time = Date()

    /// 기기 위치 한 건을 전달한다.
    ///
    /// - Parameters:
    ///   - point: 측정 좌표다.
    ///   - seconds: 기준 시각에서 경과한 시간(초)이다.
    ///   - accuracy: 수평 오차(미터)다.
    func send(_ point: Coordinate, _ seconds: Double, accuracy: Double = 5) {
      /// 측정 시각과 정확도를 포함한 좌표다.
      let fix = WalkingFix(
        coordinate: point,
        accuracy: accuracy,
        date: time.addingTimeInterval(seconds)
      )
      tracker.send?(.success(fix))
    }

    /// 실패와 성공 상태가 반영될 때까지 기다린다.
    ///
    /// - Parameter expected: 확인할 경로 상태다.
    func waitForState(_ expected: WalkingRouteState) async {
      /// 응답 처리를 기다리는 마지막 시각이다.
      let deadline = Date().addingTimeInterval(3)
      while model.routeState != expected {
        precondition(Date() < deadline, "예상한 경로 상태로 바뀌지 않았습니다.")
        await Task.yield()
      }
    }

    /// 상세 진입 전 카메라다.
    let camera = MapCamera(center: mid, zoomLevel: 15)
    model.resultsScrollOffset = 42
    model.updateCamera(camera)
    model.prepareForDetailEntry()
    model.beginWalkingRoute(origin: start, destination: place, preview: route)
    precondition(model.progress?.remainingMeters == 240 && tracker.send == nil)
    model.setMapActive(true)
    /// 안내 종료 뒤 도착한 위치를 재현할 함수다.
    guard let late = tracker.send else { fatalError("추적이 시작되지 않았습니다.") }
    /// 안내 중에는 탐색 화면과 다른 중심과 방향으로 확대한다.
    let overview = MapCamera(center: end, zoomLevel: 16, rotation: 1.3)
    model.updateCamera(overview)
    model.zoomRoute(by: 1, within: 15...17)
    precondition(
      model.consumePendingCameraTarget() == MapCamera(
        center: end,
        zoomLevel: 17,
        rotation: 1.3
      )
    )
    model.zoomRoute(by: 1, within: 15...17)
    precondition(model.consumePendingCameraTarget() == nil)
    model.zoomRoute(by: -1, within: 15...17)
    precondition(model.consumePendingCameraTarget() == overview)
    model.zoomRoute(by: -1, within: 15...17)
    precondition(model.consumePendingCameraTarget()?.zoomLevel == 15)
    model.zoomRoute(by: -1, within: 15...17)
    precondition(model.consumePendingCameraTarget() == nil && model.camera == camera)

    /// 내 위치만 보기를 끌 때 복원할 마지막 경로 화면이다.
    let savedCamera = model.routeCamera
    model.toggleGuidanceLocation()
    precondition(model.showsLocationOnly && model.isFollowing)
    /// 내 위치 버튼으로 이동한 뒤 지도에서 보고한 카메라다.
    guard let following = model.consumePendingCameraTarget() else { fatalError("위치 이동 실패") }
    precondition(following.center == start)
    model.updateCamera(following)
    model.zoomRoute(by: -1, within: 1...21)
    precondition(model.consumePendingCameraTarget()?.zoomLevel == 17)
    send(mid, 1)
    precondition(model.progress?.remainingMeters == 120 && model.progress?.remainingSeconds == 90)
    precondition(model.consumePendingCameraTarget() == MapCamera(center: mid, zoomLevel: 17))
    model.pauseFollowing()
    precondition(model.showsLocationOnly && !model.isFollowing)
    model.toggleGuidanceLocation()
    precondition(!model.showsLocationOnly && model.consumePendingCameraTarget() == savedCamera)
    precondition(model.userCoordinate == mid && model.progress?.remainingMeters == 120)
    model.toggleGuidanceLocation()
    precondition(model.consumePendingCameraTarget()?.center == mid)
    model.showRouteOverview()
    precondition(!model.showsLocationOnly && !model.isFollowing)
    send(Coordinate(latitude: 37.001, longitude: 127.002), 2)
    precondition(model.progress?.isOffRoute == true && model.consumePendingCameraTarget() == nil)
    model.setMapActive(false)
    precondition(tracker.send == nil && model.isRouteActive)
    model.setMapActive(true)
    tracker.send?(.failure(.denied))
    precondition(model.trackingMessage != nil)
    send(end, 3)
    send(end, 4)
    send(end, 5, accuracy: 70)
    send(end, 6)
    precondition(model.progress?.hasArrived == false)
    send(end, 8)
    precondition(model.progress?.hasArrived == true && tracker.send == nil)
    model.toggleGuidanceLocation()
    model.resultsScrollOffset = 0
    model.endWalkingRoute()
    precondition(!model.showsLocationOnly)
    late(.success(WalkingFix(coordinate: start, accuracy: 5, date: Date())))
    precondition(model.routeCamera == nil)
    precondition(model.userCoordinate == end && model.resultsScrollOffset == 42)
    precondition(model.consumePendingCameraTarget() == camera && !model.isRouteActive)
    /// 미리보기 경로를 재사용할 때 발생한 조회 횟수다.
    let count = await routes.requests.count
    precondition(count == 0)

    model.beginWalkingRoute(origin: start, destination: place)
    await routes.respond(.failure(ServiceError.noRoute))
    await waitForState(.failed(origin: start, destination: place))
    model.retryWalkingRoute()
    await routes.respond(.success(route))
    await waitForState(.loaded(origin: start, destination: place, route: route))
    /// 재시도 전후의 실제 요청 좌표다.
    let requests = await routes.requests
    precondition(requests.count == 2 && requests.allSatisfy { $0.0 == start && $0.1 == end })
    model.endWalkingRoute()
    model.beginWalkingRoute(origin: start, destination: place)
    model.endWalkingRoute()
    await routes.respond(.success(route))
    await Task.yield()
    precondition(model.routeState == .idle && tracker.send == nil)
    print("도보 안내의 회전, 거리, 지도 방향, 확대·축소, 경로 재사용, 진행률, 추적, 도착, 복원, 재시도, 늦은 응답 검사 통과")
  }
}
