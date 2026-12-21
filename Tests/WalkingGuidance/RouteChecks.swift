import Foundation

/// 하위 작업이 응답 처리를 끝낼 때까지 살아 있는 표식이다.
nonisolated final class RequestToken: Sendable {}

/// 도보 응답 처리와 중복 요청, 취소 처리를 검증한다.
extension Checks {
  /// 지도에서 시작한 조회 작업이 물려받는 표식이다.
  static let token = TaskLocal<RequestToken?>(wrappedValue: nil)

  /// 출발지와 경도도 달라 좌표를 바꿔 전달하는 오류를 구별할 수 있는 도착지다.
  static let responseEnd = Coordinate(latitude: 37.002, longitude: 127.003)

  /// 백엔드와 공유하는 정상 응답을 읽는다.
  ///
  /// - Returns: 경로 응답 JSON이다.
  /// - Throws: 예시 파일을 읽지 못하면 발생한다.
  static func routeSample() throws -> String {
    return try String(
      contentsOfFile: "../../Tests/WalkingGuidance/walking-route.json",
      encoding: .utf8
    )
  }

  /// AWS 경로 요청을 가로채 입력값과 이동 수단을 확인한다.
  ///
  /// - Parameters:
  ///   - json: 서버 응답 예시다.
  ///   - mode: 조회할 이동 수단이다.
  ///   - status: 서버가 반환하는 상태 코드다.
  /// - Returns: 앱에서 읽은 경로다.
  /// - Throws: 요청 형식이 다르거나 응답을 처리할 수 없으면 발생한다.
  static func decode(
    _ json: String,
    mode: URLSessionRouteService.Mode = .walking,
    status: Int = 200
  ) async throws -> WalkingRoute {
    /// 외부 통신을 차단하는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    ActivitySearchStub.exchange.withLock { $0 = .init(status: status, data: Data(json.utf8)) }
    /// 실제 앱에서 사용할 경로 서비스다.
    let service = URLSessionRouteService(mode: mode, session: session)

    /// 지도에 전달할 경로다.
    let route = try await service.route(from: self.start, to: self.responseEnd)

    /// 전송한 요청과 본문이다.
    let sent = ActivitySearchStub.exchange.withLock { $0 }
    guard
      let request = sent.request,
      let data = sent.body,
      let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      throw Failure(description: "경로 요청 누락")
    }

    try check(sent.count == 1 && request.httpMethod == "POST", "단일 요청")
    try check(request.url == RoutusAPI.baseURL?.appendingPathComponent("routes/search"), "AWS")
    try check(request.value(forHTTPHeaderField: "Authorization") == nil, "인증 헤더")
    try check(body.count == 3 && body["mode"] as? String == mode.rawValue, "이동 수단")
    try check(body["origin"] as? [String: Double] == ["latitude": 37, "longitude": 127], "출발")
    try check(
      body["destination"] as? [String: Double] == ["latitude": 37.002, "longitude": 127.003],
      "도착"
    )
    return route
  }

  /// 도보 경로의 좌표와 안내 순번을 확인한다.
  ///
  /// - Throws: 거리, 시간 또는 경로가 다르면 실패한다.
  static func checkResponse() async throws {
    /// 서버가 구간 경계를 합친 도보 경로다.
    let result = try await self.decode(self.routeSample())

    /// 두 구간이 만나는 좌표다.
    let mid = Coordinate(latitude: 37.001, longitude: 127)
    try check(result.coordinates == [self.start, mid, self.responseEnd], "경위도 또는 중복 경계")
    try check(result.guidanceByIndex == [1: "직진"], "두 번째 구간 안내 순번")
    try check(result.distanceMeters == 240 && result.expectedTravelTimeSeconds == 180, "단위")
  }

  /// 자전거 요청 주소와 좌표 순서, 거리와 시간을 함께 확인한다.
  ///
  /// - Throws: 자전거 경로 요청이나 응답 변환이 잘못되면 실패한다.
  static func checkBicycleResponse() async throws {
    /// 같은 경로의 자전거 응답이다.
    let json = try self.routeSample().replacingOccurrences(of: "walking", with: "bicycle")

    /// 자전거 전용 서비스에서 읽은 경로다.
    let route = try await self.decode(json, mode: .bicycle)

    try check(route.coordinates.last == self.responseEnd, "자전거 좌표 순서")
    try check(route.distanceMeters == 240 && route.expectedTravelTimeSeconds == 180, "자전거 단위")
  }

  /// 서버의 실패 코드가 기존 안내에 대응하는지 확인한다.
  ///
  /// - Throws: 잘못된 응답을 허용하거나 오류 종류가 다르면 실패한다.
  static func checkInvalid() async throws {
    /// 서버 오류별 기존 앱의 오류 유형이다.
    let cases: [(Int, String, ServiceError)] = [
      (422, "route_too_far", .routeTooFar), (422, "no_route", .noRoute),
      (429, "rate_limited", .rateLimited), (503, "service_disabled", .serviceDisabled),
      (503, "unauthorized", .unauthorized), (502, "route_unavailable", .server(statusCode: 502))
    ]

    for (status, code, expected) in cases {
      do {
        _ = try await self.decode(#"{"error":{"code":"\#(code)"}}"#, status: status)
        throw Failure(description: "오류 무시")
      } catch let error as ServiceError {
        try check(error == expected, "오류 변환")
      }
    }
  }

  /// 잘못된 좌표와 안내 순번 또는 이동 수단을 차단한다.
  ///
  /// - Throws: 잘못된 경로를 허용하면 실패한다.
  static func checkRoutePayload() async throws {
    /// 일부 필드를 바꿔 검사할 경로다.
    let sample = try self.routeSample()
    for (key, value) in [("walking", "bicycle"), ("127.003", "181"), ("240", "-1"),
      (#"Index": 1"#, #"Index": 3"#), ("[127, 37]", "[127]")] {
      do {
        _ = try await self.decode(sample.replacingOccurrences(of: key, with: value))

        throw Failure(description: "잘못된 경로 수락")
      } catch ServiceError.decoding {}
    }
  }

  /// 잘못된 입력은 요청 전에 거른다.
  ///
  /// - Throws: 잘못된 요청이 전송되면 실패한다.
  static func checkRouteInput() async throws {
    /// 모의 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    ActivitySearchStub.exchange.withLock { $0 = .init() }
    /// 잘못된 좌표를 받을 서비스다.
    let service = URLSessionRouteService(session: session)
    for point in [self.start, Coordinate(latitude: 91, longitude: 0)] {
      do {
        _ = try await service.route(from: self.start, to: point)

        throw Failure(description: "잘못된 출발지와 목적지 허용")
      } catch ServiceError.noRoute {}
    }
    try check(ActivitySearchStub.exchange.withLock { $0.count } == 0, "잘못된 요청 전송")
  }

  /// 길찾기를 닫으면 보류 중인 응답도 취소한다.
  ///
  /// - Throws: 취소가 전파되지 않으면 실패한다.
  static func checkRouteCancellation() async throws {
    /// 테스트용 전송 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 응답을 보류할 서비스다.
    let service = URLSessionRouteService(session: session)
    /// 요청 도착을 알리는 신호다.
    let (events, signal) = AsyncStream<Void>.makeStream()
    ActivitySearchStub.exchange.withLock { $0 = .init(pending: signal) }

    /// 전송 시작까지 기다리는 시간을 제한한다.
    let timeout = Task {
      try await Task.sleep(for: .seconds(3))

      signal.finish()
    }

    /// 진행 중인 길찾기이다.
    let task = Task { try await service.route(from: self.start, to: self.responseEnd) }
    defer {
      task.cancel()
      timeout.cancel()
      signal.finish()
    }
    /// 전송 시작을 기다리는 반복자다.
    var iterator = events.makeAsyncIterator()
    guard
      await iterator.next() != nil
    else {
      throw Failure(description: "전송 시간 초과")
    }

    task.cancel()

    do {
      _ = try await task.value

      throw Failure(description: "취소 누락")
    } catch is CancellationError {}
  }

  /// 비동기 작업의 상태 변화를 제한 시간 내에 확인한다.
  ///
  /// - Parameters:
  ///   - message: 시간 초과 시 출력할 내용이다.
  ///   - ready: 기다리는 상태에 도달했는지 확인하는 함수다.
  /// - Throws: 3초 안에 조건을 만족하지 못하면 실패한다.
  static func wait(_ message: String, until ready: () async -> Bool) async throws {
    /// 상태 확인을 중단할 시각이다.
    let deadline = ContinuousClock.now + .seconds(3)
    while !(await ready()) {
      try check(.now < deadline, message)

      await Task.yield()
    }
  }

  /// 실패 후 재시도 버튼을 연달아 눌러도 한 번만 다시 조회한다.
  ///
  /// - Throws: 요청 수나 좌표, 조회 상태가 다르면 실패한다.
  static func checkRetry() async throws {
    /// 요청을 기록하는 서비스다.
    let routes = Routes()

    /// 위치 센서를 대체한 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: routes,
      tracker: Tracker()
    )

    /// 선택한 장소의 실제 목적지다.
    let target = PlaceDetailViewModel(place: self.place).destination(at: self.end)

    await routes.respond(0, with: .failure(.noRoute))

    model.beginWalkingRoute(origin: self.start, destination: target)
    try await self.wait("실패 상태 누락") {
      model.routeState == .failed(origin: self.start, destination: target)
    }
    model.retryWalkingRoute()
    model.retryWalkingRoute()

    await routes.respond(1, with: .success(self.route))

    try await self.wait("재시도 성공 상태 누락") {
      model.routeState == .loaded(origin: self.start, destination: target, route: self.route)
    }

    /// 재시도 전후에 기록한 좌표다.
    let requests = await routes.requests

    try check(requests.count == 2, "총 조회 횟수 \(requests.count)")
    try check(requests.allSatisfy { $0.0 == self.start && $0.1 == self.end }, "좌표 변경")
    model.endWalkingRoute()
  }

  /// 조회 중 종료한 뒤 도착한 성공 응답을 무시한다.
  ///
  /// - Throws: 초기 화면이 표시되지 않거나 안내가 재개되면 실패한다.
  static func checkEnd() async throws {
    try await self.checkLate(replace: false)
  }

  /// 새 경로를 받은 뒤 이전 조회의 실패를 무시한다.
  ///
  /// - Throws: 이전 요청이 새 안내 상태를 덮어쓰면 실패한다.
  static func checkReplacement() async throws {
    try await self.checkLate(replace: true)
  }

  /// 첫 요청이 처리될 때까지 기다린 후 가장 최근의 상태를 확인한다.
  ///
  /// - Parameter replace: 첫 요청을 새 요청으로 교체할지 종료할지 결정한다.
  /// - Throws: 응답 순서에 따라 최종 상태가 달라지면 실패한다.
  static func checkLate(replace: Bool) async throws {
    /// 지연 응답을 제어할 서비스다.
    let routes = Routes()
    /// 추적 시작 여부를 기록하는 센서다.
    let tracker = Tracker()

    /// 종료와 새 조회를 처리할 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: routes,
      tracker: tracker
    )

    /// 첫 요청과 두 번째 요청이 공유하는 목적지다.
    let target = PlaceDetailViewModel(place: self.place).destination(at: self.end)
    model.setMapActive(true)
    model.resultsScrollOffset = 42
    model.prepareForDetailEntry()
    /// 요청 작업이 완료되면 해제되는 표식의 약한 참조다.
    weak var pending: RequestToken?
    self.token.withValue(RequestToken()) {
      pending = self.token.get()
      model.beginWalkingRoute(origin: self.start, destination: target)
    }

    try await self.wait("첫 요청 누락") { await routes.requests.count == 1 }
    try check(pending != nil, "첫 요청 작업의 표식 누락")
    try check(model.routeState == .loading(origin: self.start, destination: target), "로딩 누락")
    if replace {
      /// 새 경로를 구별할 출발지다.
      let mid = Coordinate(latitude: 37.001, longitude: 127)
      model.beginWalkingRoute(origin: mid, destination: target)

      await routes.respond(1, with: .success(self.route))

      /// 새 경로를 받은 뒤 유지해야 할 상태다.
      let expected = WalkingRouteState.loaded(origin: mid, destination: target, route: self.route)
      try await self.wait("두 번째 경로 조회 실패") { model.routeState == expected }

      await routes.respond(0, with: .failure(.network))

      try await self.wait("이전 실패 응답 처리 지연") { pending == nil }
      try check(model.routeState == expected && tracker.send != nil, "새 경로 덮어쓰기")
      model.endWalkingRoute()
    } else {
      model.resultsScrollOffset = 0
      model.endWalkingRoute()

      await routes.respond(0, with: .success(self.route))

      try await self.wait("종료 후 응답 처리 지연") { pending == nil }
      try check(model.routeState == .idle && tracker.send == nil, "종료 후 안내 재개")
      try check(model.resultsScrollOffset == 0, "조회 종료 후 스크롤 잔존")
    }
  }
}

/// 안내를 시작하지 않고 상세에서 뒤로 가는 흐름을 확인한다.
extension Checks {
  /// 추천 목록의 펼침과 표시 상태를 재검색 없이 복원한다.
  ///
  /// - Throws: 결과의 순서나 펼침 또는 기존 목록 상태가 달라지면 실패한다.
  static func checkResults() async throws {
    /// 한 묶음의 최대 표시 수를 넘는 가상 결과를 제공하는 검색 서비스다.
    let search = Search()
    search.places = (0..<12).map { index in
      Place(
        id: String(index),
        name: "장소 \(index)",
        category: "공원",
        coordinate: self.end,
        distanceMeters: 222,
        details: nil,
        recommendation: nil
      )
    }

    /// 추천 목록과 안내 상태를 함께 관리하는 지도다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )

    model.submitSearch(.conditions(center: self.start, keyword: nil, filters: SearchFilters()))
    try await self.wait("추천 목록 로딩 실패") { model.canShowMoreRecommendations }
    try check(model.places == Array(search.places.prefix(3)), "최초 추천 수 또는 순서 변경")
    model.prepareForDetailEntry()
    model.showMoreRecommendations()
    model.restoreAfterDetail()
    try check(model.canShowMoreRecommendations, "상세 진입 전 접힌 상태 복원 실패")
    model.showMoreRecommendations()
    try check(!model.canShowMoreRecommendations, "펼친 뒤 더보기 노출")
    for open in [true, false] {
      if !open {
        model.closeSheet()
      }
      model.resultsScrollOffset = 24
      model.prepareForDetailEntry()
      model.showMoreRecommendations()
      // 열림 상태를 뒤집어 복원 코드가 빠지면 반드시 실패하게 한다.
      if open {
        model.closeSheet()
      } else {
        model.selectPlace(id: "0")
      }
      try check(model.isSheetOpen != open, "복원 전 목록 상태 변경 실패")
      model.restoreAfterDetail()
      try check(model.places == Array(search.places.prefix(10)), "추천 순서 또는 펼침 변경")
      try check(model.isSheetOpen == open, "목록 열림 상태 변경")
      try check(model.resultsScrollOffset == 24, "목록 스크롤 복원 실패")
      try check(search.count == 1, "상세 복귀 시 검색 재실행")
    }
  }
}

/// 상세에서 뒤로 가기와 안내 종료의 서로 다른 동작을 확인한다.
extension Checks {
  /// 검색 조건과 결과 순서를 유지하고 닫힌 목록만 다시 연다.
  ///
  /// - Throws: 검색을 다시 실행하거나 기존 결과와 표시 상태가 달라지면 실패한다.
  static func checkKeywordReturn() async throws {
    /// 거리순으로 재정렬하면 순서가 바뀌는 장소 두 곳이다.
    let search = Search()
    search.places = [300, 100].map { distance in
      Place(
        id: String(distance),
        name: "카페 \(distance)",
        category: "카페",
        coordinate: self.end,
        distanceMeters: distance,
        details: nil,
        recommendation: nil
      )
    }

    /// 키워드 검색 결과를 보관할 지도다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )

    /// 상세 진입 전 검색 기준점과 적용 조건이다.
    let request = PlaceSearchRequest.keyword(
      center: self.start,
      keyword: "카페",
      filters: SearchFilters(maxDistanceMeters: 500, maxBudgetKRWPerPerson: 10000)
    )

    model.submitSearch(request)
    try await self.wait("키워드 결과 누락") { model.isResultsSheetVisible }
    model.resultsScrollOffset = 36
    model.closeSheet()
    model.prepareForDetailEntry()
    model.resultsScrollOffset = 0
    model.handleBlankMapTap()
    model.restoreAfterDetail()
    try check(model.lastRequest == request && model.resultMode == .keyword, "검색 조건 변경")
    try check(model.places == search.places, "검색 결과 순서 변경")
    try check(!model.isResultsSheetVisible && model.isChromeVisible, "목록 닫기 상태 변경")
    model.handleBlankMapTap()
    try check(model.isResultsSheetVisible && model.resultsScrollOffset == 36, "목록 복원 실패")
    try check(search.count == 1, "기존 목록 대신 재검색 실행")
  }

  /// 지도만 보기에서 시작해도 안내 종료 시 초기 탐색 화면을 표시한다.
  ///
  /// - Throws: 안내 종료 후 탐색 요소가 숨겨져 있거나 목록이 표시되면 실패한다.
  static func checkMapReturn() throws {
    /// 검색 요청 없이 시작하는 지도다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: Routes(),
      tracker: Tracker()
    )

    /// 검색 결과를 만들지 않고 전달할 목적지다.
    let target = PlaceDetailViewModel(place: self.place).destination(at: self.end)
    model.handleBlankMapTap()
    try check(!model.isChromeVisible, "지도만 보기 진입 실패")
    model.prepareForDetailEntry()
    model.handleBlankMapTap()
    try check(model.isChromeVisible, "복원 전 탐색 상태 변경 실패")
    model.beginWalkingRoute(origin: self.start, destination: target, preview: self.route)
    model.endWalkingRoute()
    try check(model.isChromeVisible && !model.isResultsSheetVisible, "초기 탐색 화면 누락")
    try check(model.places.isEmpty && model.searchState == .idle, "검색 결과 잔존")
  }
}

/// 자전거 경로가 출발 핀을 다시 지나면서 생기는 선 겹침을 검증한다.
extension Checks {
  /// 성수역에서 온기 산책마당으로 향하는 앞부분만 보정하고 우회 경로는 보존한다.
  ///
  /// - Throws: 출발 핀 뒤로 실선이 남거나 실제 회전 지점이 잘리면 실패한다.
  static func checkBicycleDeparture() throws {
    /// 출발점 서쪽에 있는 도로 시작점이다.
    let behind = Coordinate(latitude: 37.54472723, longitude: 127.05511038)
    /// 첫 번째 짧은 자전거 도로의 경계다.
    let joint = Coordinate(latitude: 37.54472956, longitude: 127.05516762)
    /// 출발 핀을 다시 지나 동쪽에서 회전하는 지점이다.
    let turn = Coordinate(latitude: 37.54436935, longitude: 127.05638791)
    /// 실제 경로 끝점이다.
    let last = Coordinate(latitude: 37.5443274, longitude: 127.05646493)

    /// 지도에 전달할 자전거 표시선이다.
    var path = MapRoutePath(
      origin: MapCamera.defaultCenter,
      destination: Coordinate(latitude: 37.544288, longitude: 127.056447),
      points: [behind, joint, turn, last],
      mode: .bicycle
    )

    try check(path.displayPoints == [path.origin, turn, last], "출발 핀 뒤의 실선 제거")
    try check(path.connections == [[last, path.destination]], "겹치는 출발 점선")
    try check(path.points?.first == behind, "응답 원본 보존")

    /// 출발 핀에 도달하기 전에 남쪽으로 꺾는 별도 도로다.
    let corner = Coordinate(latitude: 37.54426, longitude: 127.05494)
    path.points = [behind, joint, corner, last]
    try check(path.displayPoints == path.points, "교차로에서 실제 우회 경로 잘림")
    try check(path.connections.first == [path.origin, behind], "별도 진입 구간 누락")
  }
}
