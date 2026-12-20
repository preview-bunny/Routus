import Foundation

/// 외부 통신 없이 앱의 검색 요청과 서버 선택 정책을 검사한다.
extension Checks {
  /// 지정한 응답을 돌려주며 요청을 기록하는 임시 세션을 만든다.
  ///
  /// - Returns: 검사 종료 시 폐기할 세션이다.
  private static func makeSearchSession() -> URLSession {
    /// 모든 호스트의 요청을 가로채는 검사 전용 설정이다.
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ActivitySearchStub.self]
    return URLSession(configuration: configuration)
  }

  /// 세 모드의 전송 형식과 정상 0건 처리를 확인한다.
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
    guard let url = URL(string: "https://routus.test/places/search") else {
      throw Failure(description: "검사 주소 오류")
    }
    /// 세 모드가 공유하는 검색 서비스다.
    let service = URLSessionPlaceSearchService(endpoint: url, session: session)
    for (mode, input) in cases {
      ActivitySearchStub.exchange.withLock { $0 = .init() }
      /// 정상 빈 응답을 디코딩한 결과다.
      let result = try await service.search(input)
      try check(result.places.isEmpty, "정상 0건 유지")
      /// 요청의 주소와 실제 전송된 본문이다.
      let sent = ActivitySearchStub.exchange.withLock { $0 }
      guard let data = sent.body,
        let body = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw Failure(description: "요청 본문 누락")
      }
      try check(sent.request?.url == url && sent.request?.httpMethod == "POST", mode)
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
}
