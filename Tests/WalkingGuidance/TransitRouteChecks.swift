import Foundation

/// 대중교통 응답 변환과 추가 요청 없는 후보 전환을 확인한다.
extension Checks {
  /// 백엔드와 함께 검사하는 지하철 및 혼합 경로를 읽는다.
  ///
  /// - Returns: 요금과 환승이 포함된 서버 응답이다.
  /// - Throws: 예시 파일을 읽을 수 없으면 실패한다.
  private static func transitSample() throws -> String {
    return try String(
      contentsOfFile: "../../Tests/WalkingGuidance/transit-route.json",
      encoding: .utf8
    )
  }

  /// 공통 AWS 경로 요청에 모의 응답을 연결한다.
  ///
  /// - Parameters:
  ///   - json: 응답 본문이다.
  ///   - status: HTTP 상태 코드다.
  ///   - session: 외부 통신을 차단하는 세션이다.
  /// - Returns: 앱과 같은 대중교통 서비스다.
  private static func transitService(
    _ json: String,
    status: Int = 200,
    session: URLSession
  ) -> URLSessionTransitRouteService {
    ActivitySearchStub.exchange.withLock { $0 = .init(status: status, data: Data(json.utf8)) }
    return URLSessionTransitRouteService(session: session)
  }

  /// 단일 요금과 범위 요금을 가진 경로를 교대로 표시한다.
  ///
  /// - Throws: 선택한 경로의 지도 좌표나 요금, 환승 단계가 일치하지 않으면 실패한다.
  static func checkTransitOptions() async throws {
    /// 외부 통신을 차단하는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 지하철과 혼합 경로를 함께 반환한다.
    let service = self.transitService(try self.transitSample(), session: session)
    /// 선택 후에도 두 지점이 바뀌지 않는 미리보기다.
    let preview = WalkingRoutePreview()
    preview.select(.transit)
    /// 요청에 사용할 도착지다.
    let end = PlaceDetailViewModel(place: self.place).destination(at: self.responseEnd)
    _ = try await preview.resolveEntry { WalkingRouteEntry(origin: self.start, destination: end) }

    /// 첫 번째 추천 경로도 직접 선택하기 전에는 지도에 표시하지 않는다.
    let first = try await preview.load(using: service)

    try check(first.transit?.fare == 1550...1550 && preview.options.count == 2, "기본 요금")
    try check(preview.route == nil && preview.selectedIndex == nil, "선택 전 경로 미표시")
    try check(TransitCategory.bus.indices(in: preview.options).isEmpty, "버스 단독 없음")
    try check(TransitCategory.subway.indices(in: preview.options) == [0], "지하철만 분류")
    /// 혼합 탭 첫 행은 원본 후보의 두 번째 경로다.
    let mixed = TransitCategory.mixed.indices(in: preview.options)
    try check(mixed == [1], "환승 도보를 포함한 혼합 경로 분류")
    preview.chooseRoute(at: mixed[0])
    try check(preview.route?.coordinates.count == 4, "환승 좌표 중복")
    try check(preview.route?.transit?.lines == "버스 2016 → 7호선", "대표 노선")
    try check(preview.route?.transit?.fare == 1500...2500, "요금 범위")
    try check(preview.route?.transit?.steps[1].descriptionText == "3번 출구", "환승 도보")
    preview.chooseRoute(at: 99)
    try check(preview.selectedIndex == 1, "잘못된 순번 무시")
    preview.chooseRoute(at: 0)
    try check(preview.route == first, "지도 선택 경로 복원")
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
    try check(body.count == 3 && body["mode"] as? String == "transit", "이동 수단")
    try check(body["origin"] as? [String: Double] == ["latitude": 37, "longitude": 127], "출발")
    try check(
      body["destination"] as? [String: Double] == ["latitude": 37.002, "longitude": 127.003],
      "도착"
    )
    preview.select(.walking)
    try check(preview.route == nil && preview.entry?.destination == end, "도보 전환")
  }

  /// 지도 대신 도보 전환을 안내할 빈 결과와 응답 해석 실패를 구별한다.
  ///
  /// - Throws: 이용할 수 없는 경로가 표시되면 실패한다.
  static func checkTransitFailure() async throws {
    /// 오류 응답과 정상 빈 결과를 재현하는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }

    /// 경로 없음과 일시적인 조회 실패를 구분한다.
    let cases: [(Int, String, ServiceError)] = [
      (422, #"{"error":{"code":"no_route"}}"#, .noRoute),
      (200, #"{"routes":[]}"#, .noRoute),
      (200, #"{"routes":[null,{},false]}"#, .decoding),
      (502, #"{"error":{"code":"invalid_route_response"}}"#, .decoding),
      (503, #"{"error":{"code":"service_disabled"}}"#, .serviceDisabled),
      (503, #"{"error":{"code":"unauthorized"}}"#, .unauthorized),
      (429, "{}", .rateLimited),
      (502, #"{"error":{"code":"route_unavailable"}}"#, .server(statusCode: 502))
    ]

    for (status, json, expected) in cases {
      /// 해당 상태 코드를 반환하는 서비스다.
      let service = self.transitService(json, status: status, session: session)

      do {
        _ = try await service.routes(from: self.start, to: self.responseEnd)

        throw Failure(description: "대중교통 경로 없음 처리 실패")
      } catch let error as ServiceError {
        try check(error == expected, "대중교통 빈 결과와 오류 구분")
      }
    }
  }
}

/// 대중교통의 승하차 지점과 실제 핀 사이의 표시를 검증한다.
extension Checks {
  /// 도보 보정 한도보다 먼 승차 지점도 연결하고 겹치는 점선은 생략한다.
  ///
  /// - Throws: 원본 경로가 잘리거나 핀과 정류장 사이 연결이 잘못되면 실패한다.
  static func checkTransitConnections() throws {
    /// 출발 핀에서 약 220미터 떨어진 승차 지점이다.
    let first = Coordinate(latitude: 37.54540703, longitude: 127.05378638)
    /// 잔향 아트룸 경로에서 하차하는 지점이다.
    let last = Coordinate(latitude: 37.54580757, longitude: 127.05152066)
    /// 서버 장소 좌표다.
    let end = Coordinate(latitude: 37.543932, longitude: 127.051308)

    /// 핀만 먼저 표시하고 경로를 수신한 경우다.
    var path = MapRoutePath(
      origin: MapCamera.defaultCenter,
      destination: end,
      points: nil,
      mode: .transit
    )

    try check(path.lines.isEmpty, "조회 전 점선 생성")
    path.points = [first, last]
    try check(path.connections == [[path.origin, first], [last, end]], "승하차 점선 누락")
    try check(path.lines.filter { $0.isConnection }.count == 2, "점선 스타일 누락")
    try check(path.lines.last?.points == [first, last], "탑승 구간 원본 변경")
    try check(path.departureBearing == path.origin.bearing(to: first), "출발 화살표 방향")
    path.points = [path.origin, last, end]
    try check(path.connections.isEmpty && path.lines.count == 1, "같은 좌표에 점선 중복")
    path.points = [path.origin, last]
    try check(path.connections == [[last, end]], "후보 변경 후 이전 출발 점선 잔존")
  }
}

/// 후보 단위 오류와 전송 전 입력 검증을 확인한다.
extension Checks {
  /// 잘못된 후보를 건너뛰고 남은 후보의 순서와 환승 상세를 확인한다.
  ///
  /// - Throws: 한 후보의 오류가 다른 후보나 선택 순번에 영향을 주면 실패한다.
  static func checkTransitPartial() async throws {
    /// 외부 통신을 차단하는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 정상 후보 사이에 잘못된 후보들을 추가할 원본이다.
    let data = Data(try self.transitSample().utf8)
    guard
      let sample = try JSONSerialization.jsonObject(with: data) as? [String: [[String: Any]]],
      let routes = sample["routes"],
      routes.count == 2
    else {
      throw Failure(description: "대중교통 예시 누락")
    }

    /// 유효 범위를 벗어난 좌표가 있는 후보는 전체를 제외한다.
    var broken = routes[0]
    broken["coordinates"] = [[127, 37], [127, 91], [128, 38]]
    /// 구간의 필수 필드가 잘못된 후보도 다른 경로에 영향을 주지 않는다.
    var missing = routes[1]
    missing["transit"] = ["transfers": 1, "steps": [["kind": "BUS"]]]
    /// 필드와 타입 오류가 섞인 응답이다.
    let items: [Any] = [NSNull(), routes[1], broken, missing, false, routes[0]]
    /// 정상 경로가 두 개 남아야 하는 모의 응답이다.
    let json = try JSONSerialization.data(withJSONObject: ["routes": items])
    /// 실제 서버 대신 응답 예시를 받는 서비스다.
    let service = self.transitService(String(decoding: json, as: UTF8.self), session: session)

    /// 앱에 전달할 최종 후보 목록이다.
    let options = try await service.routes(from: self.start, to: self.responseEnd)

    try check(options.count == 2, "일부 후보만 제외")
    try check(TransitCategory.mixed.indices(in: options) == [0], "혼합 노선 순서")
    try check(TransitCategory.subway.indices(in: options) == [1], "지하철 순서")
    try check(options.first?.transit?.transfers == 1, "환승 횟수")
    try check(
      options.first?.transit?.steps.first?.descriptionText == "성수역 승차 → 건대입구역 하차\n다른 노선 · 2017",
      "승하차와 대체 노선"
    )
  }

  /// 0원과 잘못된 범위를 구별한다.
  ///
  /// - Throws: 잘못된 범위에서 경로가 사라지거나 무료 요금이 누락되면 실패한다.
  static func checkTransitFare() async throws {
    /// 요금 응답을 재현하는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }

    /// 첫 후보는 무료이며 두 번째 후보의 범위는 뒤집혀 있다.
    let sample = try self.transitSample()
      .replacingOccurrences(of: "1550", with: "0")
      .replacingOccurrences(of: "2500", with: "1000")

    /// 두 요금 형태를 반환하는 서비스다.
    let service = self.transitService(sample, session: session)

    /// 요금이 없어도 두 후보를 모두 표시한다.
    let options = try await service.routes(from: self.start, to: self.responseEnd)

    try check(options.count == 2, "요금 누락 시 후보 보존")
    try check(options.first?.transit?.fare == 0...0, "무료 요금")
    try check(options.last?.transit?.costSummary == "환승 1회 · 요금 정보 없음", "잘못된 범위")
  }

  /// 같은 좌표와 잘못된 좌표는 서버로 전송하지 않는다.
  ///
  /// - Throws: 요청이 발생하거나 경로 없음 이외의 오류가 나오면 실패한다.
  static func checkTransitInput() async throws {
    /// 실제 요청 횟수를 기록할 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 호출되지 않아야 하는 서비스다.
    let service = self.transitService("{}", session: session)
    for end in [self.start, Coordinate(latitude: 91, longitude: 127)] {
      do {
        _ = try await service.routes(from: self.start, to: end)

        throw Failure(description: "잘못된 도착 좌표 허용")
      } catch ServiceError.noRoute {
        continue
      }
    }
    try check(ActivitySearchStub.exchange.withLock { $0.count } == 0, "잘못된 요청 차단")
  }
}
