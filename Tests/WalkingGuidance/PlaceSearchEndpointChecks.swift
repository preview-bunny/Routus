import Foundation

/// 외부 통신 없이 앱의 검색 요청과 서버 선택 정책을 검사한다.
extension Checks {
  /// 지정한 응답을 돌려주며 요청을 기록하는 임시 세션을 만든다.
  ///
  /// - Returns: 검사 종료 시 폐기할 세션이다.
  static func makeSearchSession() -> URLSession {
    /// 모든 호스트의 요청을 가로채는 검사 전용 설정이다.
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ActivitySearchStub.self]
    return URLSession(configuration: configuration)
  }

  /// 세 모드가 인증 헤더 없이 검색 조건을 보내고 정상 0건을 유지하는지 확인한다.
  ///
  /// - Throws: 요청 형식이 달라지거나 빈 응답을 잘못 처리하면 발생한다.
  static func checkPlaceSearchModes() async throws {
    /// 검색 모드별 기준점이 바뀌지 않아야 하는 성수역 좌표다.
    let center = Coordinate(latitude: 37.544628, longitude: 127.055983)
    /// 반경 500미터 이내에서 검색한다.
    let filters = SearchFilters(maxDistanceMeters: 500)

    /// 서버가 구분하는 모드와 대응하는 앱 요청이다.
    let cases: [(String, PlaceSearchRequest)] = [
      ("keyword", .keyword(center: center, keyword: "카페", filters: filters)),
      ("nearby", .nearby(center: center)),
      ("conditions", .conditions(center: center, keyword: nil, filters: filters, preferences: nil))
    ]

    /// 모의 요청을 받는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 현재 배포한 검색 주소다.
    let url = RoutusAPI.baseURL?.appendingPathComponent("places/search")
    /// 세 모드가 공유하는 검색 서비스다.
    let service = URLSessionPlaceSearchService(session: session)
    for (mode, input) in cases {
      ActivitySearchStub.exchange.withLock { $0 = .init() }

      /// 정상 빈 응답을 디코딩한 결과다.
      let result = try await service.search(input)

      try check(result.places.isEmpty, "정상 0건 유지")
      /// 요청의 주소와 실제 전송된 본문이다.
      let sent = ActivitySearchStub.exchange.withLock { $0 }
      guard
        let data = sent.body,
        let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      else {
        throw Failure(description: "요청 본문 누락")
      }

      try check(sent.count == 1, "정상 빈 결과에서 추가 요청 발생")
      try check(sent.request?.url == url && sent.request?.httpMethod == "POST", mode)
      try check(sent.request?.value(forHTTPHeaderField: "Authorization") == nil, "검색 인증 헤더")
      try check(body["mode"] as? String == mode, "검색 모드")
      /// 서버에 전달된 기준 좌표다.
      let point = body["center"] as? [String: Double]
      try check(point == ["latitude": center.latitude, "longitude": center.longitude], "기준점")
      try check(body["keyword"] as? String == (mode == "keyword" ? "카페" : nil), "검색어")
      /// 주변 검색에서만 반경 필터를 생략한다.
      let radius = (body["filters"] as? [String: Int])?["maxDistanceMeters"]
      try check(radius == (mode == "nearby" ? nil : 500), "반경")
    }
  }

  /// 기본 서비스가 인증 헤더 없이 같은 AWS 배포의 상세 API에 연결되는지 확인한다.
  ///
  /// - Throws: 서버, 경로, 헤더 또는 전송 횟수가 계약과 다르면 발생한다.
  static func checkDefaultDetailEndpoint() async throws {
    /// 앱 기본 주소에 대한 전송도 모의 응답으로 처리한다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    /// 실제 앱에서 기본으로 생성하는 검색 서비스다.
    let search = URLSessionPlaceSearchService(session: session)
    guard
      let detail = search.recommendationDetailService
    else {
      throw Failure(description: "상세 연결 누락")
    }

    /// 서버에 보낼 예시 요청과 기대 응답을 제공한다.
    let sample = try SampleRecommendationDetailService(caseID: "comparisonRemoved")

    /// 검사 세션에서 반환할 설명이다.
    let data = try JSONEncoder().encode(try await sample.detail(sample.request))

    ActivitySearchStub.exchange.withLock { $0 = .init(data: data) }

    _ = try await detail.detail(sample.request)

    /// 실제 상세 요청 기록이다.
    let sent = ActivitySearchStub.exchange.withLock { $0 }
    try check(sent.count == 1, "상세 호출 횟수")
    try check(sent.request?.url?.host == "7hdugz4nfe.execute-api.ap-southeast-2.amazonaws.com",
      "기본 AWS 서버")
    /// 검색 요약과 서명은 본문으로 보내며 주소에 인증 정보를 붙이지 않는다.
    let endpoint = RoutusAPI.baseURL?.appendingPathComponent("recommendations/detail")
    try check(sent.request?.url == endpoint, "상세 주소")
    try check(sent.request?.value(forHTTPHeaderField: "Authorization") == nil, "상세 인증 헤더")
  }

  /// 주소 오류가 있을 때 검색과 상세 모두 전송하지 않는다.
  ///
  /// - Throws: 잘못된 설정을 허용하거나 전송을 시도하면 발생한다.
  static func checkInvalidSearchEndpoint() async throws {
    /// 전송 시도를 감시하는 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }
    ActivitySearchStub.exchange.withLock { $0 = .init() }
    for address in [
      "", "http://routus.test/places/search", "/places/search", "https://routus.test/search",
      "https://routus.test/places/search?a=1", "https://routus.test/places/search#test"
    ] {
      /// 잘못된 설정을 주입한 서비스다.
      let service = URLSessionPlaceSearchService(endpoint: URL(string: address), session: session)
      try check(service.recommendationDetailService == nil, "상세 주소 허용")

      do {
        _ = try await service.search(.nearby(center: self.start))

        throw Failure(description: "잘못된 주소 허용")
      } catch PlaceSearchError.endpointUnavailable {
        continue
      }
    }
    try check(ActivitySearchStub.exchange.withLock { $0.count } == 0, "설정 오류 시 전송")
  }

  /// 연결 실패와 서버 오류는 자동 대체 없이 사용자가 같은 조건으로 재시도한다.
  ///
  /// - Throws: 요청 수나 재시도 조건, 응답 상태가 기대와 다르면 발생한다.
  static func checkSearchEndpointRetry() async throws {
    /// 모든 요청을 기록하는 모의 세션이다.
    let session = self.makeSearchSession()
    defer { session.invalidateAndCancel() }

    /// 재시도에서도 유지할 검색어와 반경이다.
    let input = PlaceSearchRequest.keyword(
      center: self.start,
      keyword: "카페",
      filters: .init(maxDistanceMeters: 500)
    )

    /// 서버와 네트워크 오류를 각각 검사한다.
    let failures: [ActivitySearchStub.Exchange] = [
      .init(status: 502), .init(connectionError: .notConnectedToInternet)
    ]

    for failure in failures {
      /// 검색 재시도 상태를 관리하는 실제 지도 모델이다.
      let model = MainMapViewModel(
        placeSearchService: URLSessionPlaceSearchService(session: session),
        walkingRouteService: Routes(),
        tracker: Tracker()
      )

      ActivitySearchStub.exchange.withLock { $0 = failure }
      model.submitSearch(input)
      try await self.wait("검색 실패 누락") {
        if case .failed = model.searchState {
          return true
        }
        return false
      }
      /// 사용자가 재시도하기 전 최초 요청이다.
      let first = ActivitySearchStub.exchange.withLock { $0 }
      try check(first.count == 1, "오류 시 추가 호출")
      ActivitySearchStub.exchange.withLock { $0 = .init() }
      model.retrySearch()
      try await self.wait("재시도 0건 누락") { model.statusBanner == .empty(mode: .keyword) }
      /// 재시도로 전송된 요청이다.
      let retry = ActivitySearchStub.exchange.withLock { $0 }
      try check(retry.count == 1 && retry.request?.url == first.request?.url, "재시도 주소")
      guard
        let original = first.body,
        let repeated = retry.body,
        let before = try JSONSerialization.jsonObject(with: original) as? NSDictionary,
        let after = try JSONSerialization.jsonObject(with: repeated) as? NSDictionary
      else {
        throw Failure(description: "검색 조건 누락")
      }

      try check(before == after, "재시도 검색 조건 변경")
    }
  }
}
