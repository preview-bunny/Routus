import Foundation

/// 저장한 실제 도보 응답의 지도 표시선을 따라 합성 위치를 전달한다.
extension Checks {
  /// 지도 상태와 기록기에 같은 위치를 보내고 기기 재생 자료를 저장한다.
  ///
  /// - Parameters:
  ///   - route: 앱에서 변환한 도보 경로다.
  ///   - origin: 성수역 출발 핀이다.
  ///   - destination: 장소 도착 핀이다.
  ///   - file: 장소 순번을 이름으로 하는 출력 파일의 기본 경로다.
  /// - Throws: 경로를 그릴 수 없거나 결과 기록에 실패하면 발생한다.
  static func replayWalk(
    route: WalkingRoute,
    origin: Coordinate,
    destination: Coordinate,
    file: URL
  ) throws {
    /// 경로 제공자가 반환한 데이터와 표시용 선은 섞지 않는다.
    let source = ReplayRoute(
      origin: origin,
      destination: destination,
      coordinates: route.coordinates,
      distance: route.distanceMeters,
      seconds: route.expectedTravelTimeSeconds,
      guidance: route.guidanceByIndex
    )

    try JSONEncoder().encode(source).write(to: file.appendingPathExtension("json"))
    /// 점선 구간은 실제 도로 여부를 알 수 없으므로 핀까지의 가상 이동으로만 사용한다.
    let path = MapRoutePath(origin: origin, destination: destination, points: route.coordinates)
    guard
      let line = path.displayPoints,
      line.count >= 2
    else {
      throw Failure(description: "재생할 표시선 없음")
    }

    /// 시작과 끝 핀까지 포함한 가상 이동 좌표다.
    var points = [origin]
    for point in line + [destination] where points.last != point {
      points.append(point)
    }

    /// 시뮬레이터가 이동할 GPX 웨이포인트다.
    let waypoints = points.map { point in
      "  <wpt lat=\"\(point.latitude)\" lon=\"\(point.longitude)\"/>"
    }

    /// 실제 이동 기록과 구별하기 위한 모의 경로 문서다.
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <gpx version="1.1" creator="Routus" xmlns="http://www.topografix.com/GPX/1/1">
    \(waypoints.joined(separator: "\n"))
    </gpx>

    """

    try xml.write(to: file.appendingPathExtension("gpx"), atomically: true, encoding: .utf8)

    /// 기기의 위치 이벤트를 대신한다.
    let tracker = Tracker()

    /// 네트워크 없이 앱의 안내 및 도착 상태를 재현한다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: Routes(),
      tracker: tracker
    )

    /// 장소별 기록이 섞이지 않도록 별도 파일을 사용한다.
    let log = WalkingDebugRecorder(url: file.appendingPathExtension("csv"))
    model.walkingDebug = log
    model.setMapActive(true)
    model.beginWalkingRoute(
      origin: origin,
      destination: PlaceDetailViewModel(place: self.place).destination(at: destination),
      preview: source.route
    )
    /// 실제 검사 소요 시간과 관계없이 고정된 기준 시각부터 재생한다.
    let start = Date(timeIntervalSince1970: 0)
    /// 마지막으로 보낸 위치의 모의 시각이다.
    var time = start
    log.start(at: start)
    try check(log.isRecording, "기존 파일 또는 쓰기 오류")

    /// 시작 위치와 각 구간 끝, 도착 재확인 위치를 전달한다.
    ///
    /// - Parameters:
    ///   - point: 재생할 위치다.
    ///   - speed: 합성 보행 속도(미터/초)다.
    func send(_ point: Coordinate, speed: Double) {
      /// 위치 오차 반경을 5미터로 가정한 측정값이다.
      let fix = WalkingFix(coordinate: point, accuracy: 5, date: time, speed: speed)
      tracker.send?(.success(fix))
    }

    send(origin, speed: 0)
    for (a, b) in zip(points, points.dropFirst()) {
      /// 약 1초마다 한 번씩 보간하여 짧은 회전 구간의 끝점도 통과한다.
      let duration = GeoMath.distanceMeters(from: a, to: b) / 1.35
      /// 구간의 측정 횟수다.
      let count = max(1, Int(ceil(duration)))
      for step in 1...count {
        if !log.isRecording {
          break
        }
        /// 구간 시작점부터 진행한 비율이다.
        let fraction = Double(step) / Double(count)

        /// 현재 구간을 선형으로 보간한 위치다.
        let point = Coordinate(
          latitude: a.latitude + (b.latitude - a.latitude) * fraction,
          longitude: a.longitude + (b.longitude - a.longitude) * fraction
        )

        time.addTimeInterval(duration / Double(count))
        send(point, speed: 1.35)
      }
    }
    for _ in 1...4 where log.isRecording {
      time.addTimeInterval(1)
      send(destination, speed: 0)
    }
    log.stop(at: time)
    try check(log.errorMessage == nil && log.count > 0, "위치 기록 실패")
    model.endWalkingRoute()
  }
}

/// 회귀 검사는 저장한 카카오 응답이 없는 환경에서도 실행한다.
extension Checks {
  /// 핀 보정으로 첫 좌표가 달라지거나 도로 끝과 건물 핀이 떨어져도 정상 안내한다.
  ///
  /// - Throws: 시작부터 이탈하거나 마지막 보조선에 회전을 만들면 실패한다.
  static func checkPinnedProgress() throws {
    /// 원본 시작점보다 약 80m 앞에서 출발한다.
    let origin = Coordinate(latitude: 37, longitude: 127)
    /// 첫 보행로와 같은 방향에 있는 좌표다.
    let first = Coordinate(latitude: 37.00072, longitude: 127)
    /// 동쪽으로 방향을 바꾸는 실제 도로의 회전점이다.
    let corner = Coordinate(latitude: 37.001, longitude: 127)
    /// 마지막 도로 지점이다.
    let last = Coordinate(latitude: 37.001, longitude: 127.001)
    /// 보행로에서 북쪽으로 약 90m 떨어진 장소 핀이다.
    let end = Coordinate(latitude: 37.0018, longitude: 127.001)

    /// 한 칸 밀린 도로 안내가 사라지지 않는지 확인한다.
    let route = WalkingRoute(
      coordinates: [first, corner, last],
      distanceMeters: 290,
      expectedTravelTimeSeconds: 210,
      guidanceByIndex: [1: "우회전"]
    )

    /// 출발 핀부터 실제 목적지까지 진행하는 상태다.
    var progress = WalkingRouteProgress(route: route, destination: end, origin: origin)
    /// 기준 시각과 상대적인 도착 확인 시각을 사용한다.
    let time = Date()
    progress.update(at: origin, accuracy: 5, date: time)
    try check(!progress.isOffRoute && progress.remainingMeters == 290, "출발 즉시 이탈")
    try check(progress.upcoming.first?.detail == "우회전", "원본 회전 문구 누락")
    progress.update(at: last, accuracy: 5, date: time.addingTimeInterval(150))
    try check(progress.upcoming.first?.direction == .destination, "보조선에서 가짜 회전")
    try check(progress.remainingMeters > 0, "입구에서 잔여 거리 소진")
    for seconds in [210.0, 213] {
      progress.update(at: end, accuracy: 5, date: time.addingTimeInterval(seconds))
    }
    try check(progress.hasArrived && !progress.isOffRoute, "실제 장소 핀에서 미도착")

    /// 보조선 허용 범위 밖의 좌표까지 직선으로 안내하지 않는다.
    let distant = Coordinate(latitude: 37.003, longitude: 127.001)
    progress = WalkingRouteProgress(route: route, destination: distant, origin: origin)
    progress.update(at: distant, accuracy: 5, date: time)
    progress.update(at: distant, accuracy: 5, date: time.addingTimeInterval(3))
    try check(progress.isOffRoute && !progress.hasArrived, "먼 도착 핀에 가짜 보행로 생성")

    /// 표시선에서 잘린 출발지 뒤 구간을 이미 걸은 것으로 처리하지 않는다.
    let clipped = WalkingRoute(
      coordinates: [origin, corner],
      distanceMeters: 130,
      expectedTravelTimeSeconds: 100
    )

    progress = WalkingRouteProgress(route: clipped, destination: corner, origin: first)
    progress.update(at: first, accuracy: 5, date: time)
    try check(progress.remainingMeters == 130, "출발지 뒤 도로로 잔여 거리 감소")
  }

  /// 50미터 모의 경로로 자동 재생 파일과 기록 형식을 검증한다.
  ///
  /// - Throws: 짧은 경로 재생이나 자동 도착 기록이 누락되면 실패한다.
  static func checkShortReplay() throws {
    /// 출력 경로가 없으면 검사 종료 시 임시 파일을 정리한다.
    let directory = ProcessInfo.processInfo.environment["ROUTUS_REPLAY_OUTPUT"]
    /// 독립 실행할 때 사용할 임시 디렉터리다.
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    /// 50미터 모의 시나리오의 결과 경로다.
    let folder = directory.map { URL(fileURLWithPath: $0) } ?? temp
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      if directory == nil {
        // 임시 파일 정리 실패가 검사 결과를 덮어쓰지 않게 한다.
        try? FileManager.default.removeItem(at: temp)
      }
    }
    /// 성수역을 기준으로 한 가상 직선이다.
    let origin = MapCamera.defaultCenter
    /// 북쪽으로 약 50미터 떨어진 도착점이다.
    let end = Coordinate(latitude: origin.latitude + 50 / 111_320, longitude: origin.longitude)
    /// 다른 장소 순번과 구별되는 파일명이다.
    let file = folder.appendingPathComponent("synthetic-50")
    try replayWalk(
      route: WalkingRoute(
        coordinates: [origin, end],
        distanceMeters: 50,
        expectedTravelTimeSeconds: 37
      ),
      origin: origin,
      destination: end,
      file: file
    )
    /// 재생 결과에 자동 도착이 기록되어야 한다.
    let text = try String(contentsOf: file.appendingPathExtension("csv"), encoding: .utf8)
    try check(text.contains(",정상,도착,"), "50m 자동 도착 누락")
  }
}
