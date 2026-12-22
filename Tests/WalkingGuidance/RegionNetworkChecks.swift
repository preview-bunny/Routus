import Foundation

/// 실제 앱의 요청을 모의 세션에서 받아 지역과 주소 조회 계약을 검사한다.
extension Checks {
  /// 한 번의 AWS 요청에서 경로와 자격 정보 유무를 확인한다.
  ///
  /// - Parameter path: 배포 단계를 포함한 API 경로다.
  /// - Returns: 전송한 JSON 객체다.
  /// - Throws: 전송 대상, 요청 횟수 또는 형식이 다르면 발생한다.
  private static func regionBody(_ path: String) throws -> [String: Any] {
    /// 세션에 기록된 요청이다.
    let sent = ActivitySearchStub.exchange.withLock { $0 }
    guard
      let request = sent.request,
      let data = sent.body,
      let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      throw Failure(description: "요청 본문 누락")
    }

    try check(sent.count == 1 && request.httpMethod == "POST", "단일 POST 요청")
    try check(request.url?.path == path && request.url?.query == nil, "요청 경로")
    try check(request.value(forHTTPHeaderField: "Authorization") == nil, "인증 헤더 전달")
    return body
  }

  /// 검색어 정리와 기존 지역 식별자 및 좌표를 검증한다.
  ///
  /// - Throws: 빈 검색이 전송되거나 응답이 변형되면 발생한다.
  static func checkRegionSearch() async throws {
    /// 외부 통신을 차단한 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 기본 API Gateway를 사용하는 서비스다.
    let service = URLSessionRegionService(session: session)

    /// 서버에서 반환하는 두 종류의 지역이다.
    let json = """
      {"regions":[{"id":"station-1","name":"성수역","subtitle":null,
      "center":{"latitude":37.54,"longitude":127.05}},
      {"id":"address-127-37","name":"성수동","subtitle":"서울 성동구",
      "center":{"latitude":37,"longitude":127}}]}
      """

    ActivitySearchStub.exchange.withLock { $0 = .init(data: Data(json.utf8)) }

    try check(try await service.searchRegions(matching: "  ").isEmpty, "빈 검색")

    /// 공백을 제거한 실제 검색 결과다.
    let regions = try await service.searchRegions(matching: " 성수 ")

    /// 전송한 검색어다.
    let body = try self.regionBody("/regions/search")
    try check(body["query"] as? String == "성수", "검색어")
    /// 공통 검색 서버와 일치해야 하는 호스트다.
    let host = ActivitySearchStub.exchange.withLock { $0.request?.url?.host }
    try check(host == RoutusAPI.baseURL?.host, "AWS 공통 서버")
    try check(regions.map(\.id) == ["station-1", "address-127-37"], "지역 순서 및 ID")
    try check(regions.first?.center == Coordinate(latitude: 37.54, longitude: 127.05), "좌표")
    try check(regions.last?.subtitle == "서울 성동구", "주소 표시")
  }

  /// 두 표시 주소는 각각 한 번만 조회하고 좌표 순서를 보존한다.
  ///
  /// - Throws: 조회 종류나 좌표 또는 표시 주소가 다르면 발생한다.
  static func checkAddressLookup() async throws {
    /// 테스트용 전송 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }

    /// 배포 단계가 있는 서버로 연결한다.
    let service = URLSessionRegionService(
      baseURL: URL(string: "https://routus.test/dev"),
      session: session
    )

    /// 확인할 좌표다.
    let point = Coordinate(latitude: 37.54, longitude: 127.05)
    for kind in ["region", "street"] {
      ActivitySearchStub.exchange.withLock { $0 = .init(data: Data(#"{"address":"서울"}"#.utf8)) }

      /// 기존 화면에 전달될 주소다.
      let address = kind == "region"
        ? try await service.address(at: point) : await service.streetAddress(at: point)

      try check(address == "서울", "표시 주소")
      /// 주소 종류와 기준점이다.
      let body = try self.regionBody("/dev/locations/address")
      try check(body["kind"] as? String == kind, "주소 종류")
      try check(body["latitude"] as? Double == point.latitude, "위도")
      try check(body["longitude"] as? Double == point.longitude, "경도")
    }
    ActivitySearchStub.exchange.withLock { $0 = .init(data: Data(#"{"address":null}"#.utf8)) }

    try check(try await service.address(at: point) == nil, "주소 없음")

    ActivitySearchStub.exchange.withLock { $0 = .init(status: 502) }

    try check(await service.streetAddress(at: point) == nil, "도로명 보완 실패")
  }

  /// 미니 지도에서는 상세 주소와 행정구역 중심을 구분한다.
  ///
  /// - Throws: 정확 일치 모드나 좌표와 주소 유형이 다르면 발생한다.
  static func checkMapAddress() async throws {
    /// 카카오로 직접 전송하지 않는 주소 검색 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }

    /// 행정구역 중심만 확인된 경우다.
    let json = """
      {"center":{"latitude":37.5,"longitude":127.0},"hasSpecificAddress":false}
      """

    ActivitySearchStub.exchange.withLock { $0 = .init(data: Data(json.utf8)) }

    /// 정확 일치 검색의 응답이다.
    let result = try await URLSessionRegionService(session: session).mapAddress("성수동")

    /// 서버로 전달된 주소 검색 요청이다.
    let body = try self.regionBody("/regions/search")
    try check(body["mode"] as? String == "exact" && body["query"] as? String == "성수동", "주소")
    try check(!result.hasSpecificAddress && result.center?.latitude == 37.5, "동 중심")
  }

  /// 정상 0건과 연결 실패, 서버 오류 및 응답 오류를 구분한다.
  ///
  /// - Throws: 앱에서 사용하는 오류와 다르면 발생한다.
  static func checkRegionErrors() async throws {
    /// 테스트용 전송 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 실제 응답 변환을 확인할 서비스다.
    let service = URLSessionRegionService(session: session)
    ActivitySearchStub.exchange.withLock { $0 = .init(data: Data(#"{"regions":[]}"#.utf8)) }

    try check(try await service.searchRegions(matching: "없는곳").isEmpty, "정상 0건")

    /// 실패 응답과 예상 오류다.
    let failures: [(ActivitySearchStub.Exchange, ServiceError)] = [
      (.init(status: 429), .rateLimited),
      (.init(status: 502), .server(statusCode: 502)),
      (.init(status: 503, data: Data(#"{"error":{"code":"unauthorized"}}"#.utf8)), .unauthorized),
      (.init(connectionError: .notConnectedToInternet), .network),
      (.init(data: Data()), .decoding)
    ]

    for (fixture, expected) in failures {
      ActivitySearchStub.exchange.withLock { $0 = fixture }

      do {
        _ = try await service.searchRegions(matching: "강남역")

        throw Failure(description: "오류를 빈 성공으로 처리")
      } catch let error as ServiceError {
        try check(error == expected, "오류 변환")
      }
    }
  }

  /// 검색 도중 취소하면 네트워크 오류 안내를 띄우지 않는다.
  ///
  /// - Throws: 서비스가 취소를 전달하지 않으면 발생한다.
  static func checkRegionCancellation() async throws {
    /// 테스트용 전송 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 응답을 보류할 서비스다.
    let service = URLSessionRegionService(session: session)
    /// 요청 도착을 알리는 신호다.
    let (events, signal) = AsyncStream<Void>.makeStream()
    ActivitySearchStub.exchange.withLock { $0 = .init(pending: signal) }

    /// 전송 시작까지 기다리는 시간을 제한한다.
    let timeout = Task {
      try await Task.sleep(for: .seconds(3))

      signal.finish()
    }

    /// 진행 중인 검색이다.
    let task = Task { try await service.searchRegions(matching: "강남역") }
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
}

/// 일반 상세의 SDK 지도에 전달할 위치 선택 규칙을 확인한다.
extension Checks {
  /// 원본 좌표와 빈 입력에서는 주소를 요청하지 않는다.
  ///
  /// - Throws: 불필요한 요청이 발생하거나 위치가 바뀌면 실패한다.
  static func checkMapLocationInput() async throws {
    /// 외부 통신을 차단할 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    ActivitySearchStub.exchange.withLock { $0 = .init(data: Data()) }
    /// 요청 횟수를 기록하는 위치 결정 서비스다.
    let resolver = PlaceMapLocationResolver(regions: URLSessionRegionService(session: session))

    /// 장소에 좌표와 주소가 함께 제공된 경우다.
    let point = try await resolver.resolve(coordinate: self.start, address: "성수동")

    try check(point?.center == self.start && point?.isApproximate == false, "좌표 우선")

    /// 위치 정보가 없는 경우다.
    let empty = try await resolver.resolve(coordinate: nil, address: "  ")

    try check(empty == nil && ActivitySearchStub.exchange.withLock { $0.count } == 0, "조회 생략")
  }

  /// 주소 응답에 따라 지도 중심과 실제 목적지를 구분한다.
  ///
  /// - Throws: 주소 조회 또는 좌표 검증이 잘못되면 실패한다.
  static func checkMapLocationFallback() async throws {
    /// 모의 주소 응답을 반환하는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 주소 검색을 포함한 실제 위치 결정 서비스다.
    let resolver = PlaceMapLocationResolver(regions: URLSessionRegionService(session: session))
    for specific in [false, true] {
      /// 주소 유형만 바꿔 같은 좌표를 반환한다.
      let json = """
        {"center":{"latitude":37.5,"longitude":127},"hasSpecificAddress":\(specific)}
        """

      ActivitySearchStub.exchange.withLock { $0 = .init(data: Data(json.utf8)) }

      /// 유효하지 않은 위도 대신 주소로 찾은 위치다.
      let result = try await resolver.resolve(
        coordinate: Coordinate(latitude: 91, longitude: 127),
        address: " 성수동 "
      )

      /// 앞뒤 공백을 제거한 주소 요청이다.
      let body = try self.regionBody("/regions/search")
      try check(body["query"] as? String == "성수동" && body["mode"] as? String == "exact", "주소")
      try check(result?.center.latitude == 37.5 && result?.isApproximate == !specific, "정확도")
    }
    /// 주소에 일치하는 위치가 없는 응답이다.
    let missing = #"{"center":null,"hasSpecificAddress":false}"#
    ActivitySearchStub.exchange.withLock { $0 = .init(data: Data(missing.utf8)) }

    /// 위치를 찾지 못하면 임의의 기본 지도를 만들지 않는다.
    let result = try await resolver.resolve(coordinate: nil, address: "검색 결과 없음")

    try check(result == nil, "주소 결과 없음")
  }
}
