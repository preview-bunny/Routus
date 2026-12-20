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
