import Foundation

/// 가까운 두 지점의 지도 범위와 경로선 끝점을 검증한다.
extension Checks {
  /// 동일 지점과 수 미터 거리에서도 주변 도로를 볼 수 있어야 한다.
  ///
  /// - Throws: 표시 범위가 너무 좁거나 핀이 범위를 벗어나면 실패한다.
  static func checkShortViewport() throws {
    for end in [self.start, Coordinate(latitude: 37.00003, longitude: 127.00004)] {
      /// 하단 패널과 오른쪽 버튼이 있는 미리보기의 지도 범위다.
      let viewport = WalkingViewport(
        origin: self.start,
        destination: end,
        points: [self.start, end],
        size: CGSize(width: 320, height: 500),
        top: 64,
        bottom: 110,
        side: WalkingViewport.pinMargin,
        controlsWidth: 48
      )

      /// 화면의 가로 범위를 미터로 환산한다.
      let width = (viewport.bounds[1].longitude - viewport.bounds[0].longitude)
        * 111_320 * cos(self.start.latitude * .pi / 180)

      try check(abs(width - 60) < 0.01, "초근거리 최소 지도 폭")
      for pin in [self.start, end] {
        try check(viewport.bounds[0].latitude < pin.latitude, "하단 핀 잘림")
        try check(viewport.bounds[1].latitude > pin.latitude, "상단 핀 잘림")
      }
    }
  }

  /// 성수역과 온기 산책마당 사이에서 핀 뒤로 연장된 표시선과 배율을 검증한다.
  ///
  /// - Throws: 원본 좌표가 바뀌거나 표시선과 지도 배율이 일치하지 않으면 실패한다.
  static func checkNearbyRoute() throws {
    /// 앱의 성수역 기준점이다.
    let origin = MapCamera.defaultCenter
    /// 성수 시연용 온기 산책마당 좌표다.
    let end = Coordinate(latitude: 37.544288, longitude: 127.056447)

    /// 양쪽 핀을 지나 더 길게 이어진 가상 보행로다.
    let points = [
      Coordinate(latitude: 37.544924, longitude: 127.055106),
      Coordinate(latitude: 37.544712, longitude: 127.055553),
      Coordinate(latitude: 37.544182, longitude: 127.0566705)
    ]

    /// 표시할 경로와 원본 좌표를 함께 확인한다.
    let path = MapRoutePath(origin: origin, destination: end, points: points)
    try check(path.distanceMeters <= 1_000 && path.points == points, "1km 이내 경로의 원본 보존")
    guard
      let line = path.displayPoints,
      let first = line.first,
      let last = line.last
    else {
      throw Failure(description: "표시 경로 누락")
    }

    try check(GeoMath.distanceMeters(from: first, to: origin) < 0.01, "출발 핀 뒤로 선이 남음")
    try check(GeoMath.distanceMeters(from: last, to: end) < 0.01, "도착 핀 뒤로 선이 남음")
    try check(path.connections.isEmpty, "잘라낸 구간에 점선이 다시 나타남")

    /// 같은 화면에서 서로 다른 목적지의 확대 기준을 비교한다.
    ///
    /// - Parameters:
    ///   - destination: 목적지 좌표다.
    ///   - route: 보행로 좌표다.
    /// - Returns: 미리보기 지도에 적용할 범위다.
    func viewport(_ destination: Coordinate, _ route: [Coordinate]) -> WalkingViewport {
      return WalkingViewport(
        origin: origin,
        destination: destination,
        points: route,
        size: CGSize(width: 390, height: 600),
        top: 64,
        bottom: 110,
        side: WalkingViewport.pinMargin,
        controlsWidth: 48
      )
    }

    /// 화면에 그리는 두 점만으로 계산했을 때와 같아야 한다.
    let nearby = viewport(end, points)
    try check(nearby.maximumLevel == 19, "온기 산책마당 자동 확대 단계")
    try check(nearby.bounds == viewport(end, line).bounds, "핀 뒤의 선이 확대 범위에 포함됨")

    /// 성수역에서 약 64미터 떨어진 온기 책마루의 시연 좌표다.
    let bookstore = Coordinate(latitude: 37.54395, longitude: 127.056207)
    /// 출발 핀 뒤로 연장된 가상 직선이다.
    let extended = Coordinate(latitude: 37.544775, longitude: 127.0558965)

    /// 이전 근거리 기준을 넘는 목적지의 표시 경로다.
    let pathToBookstore = MapRoutePath(
      origin: origin,
      destination: bookstore,
      points: [extended, bookstore]
    )

    guard
      let start = pathToBookstore.displayPoints?.first
    else {
      throw Failure(description: "온기 책마루 표시 경로 누락")
    }

    try check(GeoMath.distanceMeters(from: start, to: origin) < 0.01, "책마루 출발 핀 뒤의 선")
    try check(viewport(bookstore, [extended, bookstore]).maximumLevel == 19, "책마루 자동 확대")

    /// 출발지 남쪽에서 시작해 북쪽으로 이어지는 직선의 시작점이다.
    let behind = Coordinate(latitude: origin.latitude - 0.0001, longitude: origin.longitude)

    /// 각 구간의 경계값과 경계를 1센티미터 넘긴 경우의 자동 확대 상한이다.
    let levels: [(Double, Int)] = [
      (100, 19), (100.01, 18), (200, 18), (200.01, 17),
      (500, 17), (500.01, 16), (750, 16), (1_000, 16), (1_000.01, 17)
    ]

    for (meters, level) in levels {
      /// 경계 양쪽에 놓인 목적지다.
      let pin = Coordinate(
        latitude: origin.latitude + meters / 6_371_000 * 180 / .pi,
        longitude: origin.longitude
      )

      /// 1킬로미터까지는 핀 뒤의 직선을 줄이고 더 먼 경로는 그대로 표시한다.
      let route = MapRoutePath(origin: origin, destination: pin, points: [behind, pin])
      /// 경계값을 포함한 근거리 여부다.
      let nearby = meters <= 1_000
      /// 실제 표시할 선의 시작점이다.
      guard
        let first = route.displayPoints?.first
      else {
        throw Failure(description: "표시선 누락")
      }

      /// 거리에 따라 예상되는 시작점이다.
      let expected = nearby ? origin : behind
      try check(
        GeoMath.distanceMeters(from: first, to: expected) < 0.01,
        "표시선 경계: \(meters)m"
      )
      /// 경로 전체를 포함하도록 계산한 표시 범위다.
      let area = viewport(pin, [behind, pin])
      try check(area.maximumLevel == level, "확대 경계: \(meters)m")
      try check(area.bounds[0].latitude < first.latitude, "출발점 잘림")
      try check(area.bounds[1].latitude > pin.latitude, "도착점 잘림")
    }

    /// 가까운 목적지라도 횡단보도를 거치는 경로는 줄이지 않는다.
    let detour = [origin, points[0], Coordinate(latitude: end.latitude, longitude: 127.055), end]
    /// 출발 핀에서 반대쪽으로 우회하는 경로다.
    let crossing = MapRoutePath(origin: origin, destination: end, points: detour)
    try check(crossing.displayPoints == detour, "가까운 목적지의 횡단보도 경로 손실")
    try check(viewport(end, detour).bounds[0].longitude < 127.055, "우회로가 화면 밖에 위치")
  }

  /// 핀과 경로 끝의 간격에 따라 필요한 보조선만 만든다.
  ///
  /// - Throws: 조회 중이거나 간격이 작거나 큰 경우에 보조선이 생기면 실패한다.
  static func checkConnections() throws {
    /// 조회가 시작된 상태다.
    var path = MapRoutePath(origin: self.start, destination: self.responseEnd, points: nil)
    try check(path.connections.isEmpty, "조회 중 보조선 생성")
    path.points = [self.start, self.responseEnd]
    try check(path.connections.isEmpty, "일치하는 핀에 보조선 생성")

    path.points = [
      Coordinate(latitude: 37.00001, longitude: 127),
      Coordinate(latitude: 37.0008, longitude: 127.003)
    ]
    try check(path.connections.isEmpty, "1미터 오차 또는 120미터 초과 간격에 점선 표시")

    /// 출발 핀에서 약 11미터 떨어진 보행로 시작점이다.
    let first = Coordinate(latitude: 37.0001, longitude: 127)
    path.points = [first, self.responseEnd]
    try check(path.connections == [[self.start, first]], "출발 보조선 단독 표시")
  }

  /// 출발 핀의 화살표가 표시 경로의 첫 보행 선분을 가리키는지 확인한다.
  ///
  /// - Throws: 실제 첫 구간의 방향과 어긋나거나 지도 회전이 반영되지 않으면 실패한다.
  static func checkDepartureBearing() throws {
    /// 출발 후 서쪽으로 먼저 움직이는 경로의 첫 교차로다.
    let turn = Coordinate(latitude: self.start.latitude, longitude: self.start.longitude - 0.001)
    /// 첫 교차로와 반대로 출발점 동쪽에 있는 도착지다.
    let end = Coordinate(latitude: self.start.latitude + 0.003, longitude: 127.02)
    /// 보행 선분을 불러오기 전의 경로다.
    var path = MapRoutePath(origin: self.start, destination: end, points: nil)

    try check(path.departureBearing == nil, "경로 조회 전 출발 방향 없음")
    path.points = [self.start, self.start]
    try check(path.departureBearing == nil, "겹치는 두 좌표의 출발 방향 없음")
    path.points = [self.start, self.start, turn, end]
    try check(path.departureBearing == -.pi / 2, "중복 좌표를 건너뛰고 첫 서쪽 구간을 표시")
    try check(path.departureArrowRotation(cameraRotation: 0) == -.pi * 3 / 4, "북쪽 기준 화살표")
    try check(path.departureArrowRotation(cameraRotation: .pi / 2) == -.pi / 4, "회전 후 화살표")
    try check(path.origin == self.start && path.departureBearing == -.pi / 2, "출발 좌표와 방위 유지")
  }

  /// 성수역에서 소담 디저트 바로 가는 첫 도로의 되돌림과 회전 지점을 확인한다.
  ///
  /// - Throws: 출발점부터 첫 교차로까지의 실선이나 도착 점선이 달라지면 실패한다.
  static func checkDessertBarDeparture() throws {
    /// 출발 핀 뒤에서 첫 교차로 쪽으로 이어지는 짧은 도로의 시작점이다.
    let behind = Coordinate(latitude: 37.544727, longitude: 127.055110)
    /// 첫 번째 교차로다.
    let turn = Coordinate(latitude: 37.544713, longitude: 127.055160)
    /// 남쪽으로 이동한 다음 교차로다.
    let corner = Coordinate(latitude: 37.544263, longitude: 127.054942)
    /// 도착지 근처 보행로가 끝나는 위치다.
    let last = Coordinate(latitude: 37.544510, longitude: 127.054126)
    /// 서버에 등록된 가상 장소다.
    let destination = Coordinate(latitude: 37.544266, longitude: 127.054010)

    /// 실선과 보조선을 분리해 표시할 경로다.
    let path = MapRoutePath(
      origin: MapCamera.defaultCenter,
      destination: destination,
      points: [behind, turn, corner, last]
    )

    try check(path.displayPoints == [path.origin, turn, corner, last], "소담 디저트 바 첫 회전")
    try check(path.connections == [[last, destination]], "소담 디저트 바 도착 점선")
    try check(path.points?.first == behind, "안내용 출발 좌표 변경")
  }

  /// 도로가 출발 핀 뒤에만 있는 경우 반대 방향 화살표와 겹치는 선을 방지한다.
  ///
  /// - Throws: 두 핀이 가까운 도로 끝으로 이어지지 않거나 우회로가 사라지면 실패한다.
  static func checkOverlappingRoad() throws {
    /// 두 핀보다 서쪽에 있는 도로의 바깥 끝이다.
    let west = Coordinate(latitude: 37, longitude: 126.9991)
    /// 양쪽 핀에 가까운 도로 끝이다.
    let joint = Coordinate(latitude: 37, longitude: 126.9999)
    /// 도로 남쪽에 떨어진 가상 목적지다.
    let end = Coordinate(latitude: 36.9997, longitude: 126.9999)
    /// 도로 선분 전체가 출발 핀 뒤에 있는 경우다.
    let path = MapRoutePath(origin: self.start, destination: end, points: [west, joint])
    try check(path.displayPoints == [self.start, joint], "출발 핀 반대 방향으로 연장된 선")
    try check(path.connections == [[joint, end]], "보조선 연결 오류")

    /// 교차로에서 남쪽으로 이어지는 실제 보행 구간이다.
    let bend = MapRoutePath(origin: self.start, destination: end, points: [west, joint, end])
    try check(bend.displayPoints == [self.start, joint, end], "교차로 뒤의 보행 구간 손실")
    try check(bend.connections.isEmpty, "교차로 진입 구간 오류")

    /// 50미터를 초과하는 핀 간격도 진입로와 구분해 표시한다.
    let gap = MapRoutePath(origin: west, destination: end, points: [joint, end])
    try check(gap.connections == [[west, joint]], "긴 보조선 누락")

    /// 보행로와 직각으로 만나는 출발 점선을 따라 이동하는 경우다.
    let route = WalkingRoute(
      coordinates: [joint, end],
      distanceMeters: 105,
      expectedTravelTimeSeconds: 70
    )

    /// 도로에서 50미터 넘게 떨어진 출발 핀도 점선 위에서는 정상이다.
    var progress = WalkingRouteProgress(route: route, destination: end, origin: west)
    progress.update(at: west, accuracy: 5, date: Date())
    try check(!progress.isOffRoute && progress.remainingMeters == 105, "출발 점선에서 이탈")
    try check(progress.simulationPoints == [west, joint, end], "모의 이동의 출발 점선 누락")
    try check(progress.upcoming.first?.direction == .destination, "출발 점선에 가짜 회전 생성")

    /// 지도에서 연결하지 않는 120미터 밖의 핀은 경로에 포함하지 않는다.
    let distant = Coordinate(latitude: 37, longitude: 126.998)
    progress = WalkingRouteProgress(route: route, destination: end, origin: distant)
    progress.update(at: distant, accuracy: 5, date: Date())
    try check(progress.isOffRoute && progress.simulationPoints == [joint, end], "먼 출발 핀 연결")
  }

  /// 온기 쇼룸 좌표와 가상의 횡단보도 우회 경로로 원본 보존과 지도 여백을 검증한다.
  ///
  /// - Throws: 서버 경로, 회전 안내, 보조선 또는 표시 영역이 다르면 실패한다.
  static func checkDetour() throws {
    /// 목적지에서 약 65미터 떨어진 가상의 출발지다.
    let origin = Coordinate(latitude: 37.54432, longitude: 127.05635)
    /// 성수 시연 데이터에 등록된 온기 쇼룸 좌표다.
    let destination = Coordinate(latitude: 37.544862, longitude: 127.056623)

    /// 서쪽으로 돌아가 길을 건넌 뒤 동쪽으로 이동하는 가상 응답이다.
    let json = """
      {"route":{"properties":{"totalDistance":294,"totalTime":230},"legs":[{"steps":[
        {"path":{"points":[[127.0561,37.54432],[127.05495,37.54432]]}},
        {"properties":{"guidance":"우회전"},
         "path":{"points":[[127.05495,37.54432],[127.05495,37.5447],[127.0565,37.5447]]}}
      ]}]}}
      """

    /// 중복된 단계 경계만 합친 서버 경로다.
    let route = try RecordedWalkingRoute.walkingRoute(
      from: JSONDecoder().decode(KakaoWalkingRouteResponse.self, from: Data(json.utf8))
    )

    /// 첫 보행로 좌표다.
    let first = Coordinate(latitude: 37.54432, longitude: 127.0561)
    /// 마지막 보행로 좌표다.
    let last = Coordinate(latitude: 37.5447, longitude: 127.0565)

    /// 안내 경로와 비교할 원본 좌표다.
    let expected = [
      first,
      Coordinate(latitude: 37.54432, longitude: 127.05495),
      Coordinate(latitude: 37.5447, longitude: 127.05495),
      last
    ]

    /// 지도 표시만 담당하는 경로다.
    let path = MapRoutePath(origin: origin, destination: destination, points: route.coordinates)
    try check(path.connections == [[last, destination]], "도착 점선 불일치")
    try check(path.displayPoints == [origin] + expected, "출발 실선 또는 횡단보도 누락")
    try check(path.points == expected && route.coordinates == expected, "원본 보행로 변경")
    try check(route.guidanceByIndex == [1: "우회전"], "회전 순번 변경")
    try check(route.distanceMeters == 294 && route.expectedTravelTimeSeconds == 230, "거리 변경")

    /// 지도 초기화 중 크기가 확정되지 않은 상태다.
    let initial = WalkingViewport(
      origin: origin,
      destination: destination,
      points: route.coordinates,
      size: CGSize(width: 0, height: 0),
      top: 64,
      bottom: 110,
      side: WalkingViewport.pinMargin,
      controlsWidth: 48
    )

    for size in [CGSize(width: 320, height: 500), CGSize(width: 650, height: 320)] {
      /// 초기화 또는 회전 후 실제 지도 영역이다.
      let bounds = initial.resized(to: size).bounds
      for point in expected + [origin, destination] {
        /// 화면 왼쪽에서부터의 거리(포인트)다.
        let x = size.width * (point.longitude - bounds[0].longitude)
          / (bounds[1].longitude - bounds[0].longitude)

        /// 화면 위쪽에서부터의 거리(포인트)다.
        let y = size.height * (bounds[1].latitude - point.latitude)
          / (bounds[1].latitude - bounds[0].latitude)

        try check(x >= 47.99 && x <= size.width - 95.99, "좌우 우회 경로나 핀 잘림")
        try check(y >= 63.99 && y <= size.height - 109.99, "상하단 패널과 경로 겹침")
      }
    }
  }
}
