import Foundation

/// 실제 네트워크 대신 도보 조건 검색의 HTTP 응답을 전달한다.
nonisolated final class WalkingSearchStub: URLProtocol, @unchecked Sendable {
  /// 주입한 테스트 세션의 요청을 처리한다.
  ///
  /// - Parameter request: 검색 서비스가 만든 요청이다.
  /// - Returns: 모의 응답을 사용할 수 있는지 나타낸다.
  override class func canInit(with request: URLRequest) -> Bool {
    request.url?.host == "routus.test"
  }

  /// 검색 서비스가 만든 요청을 그대로 사용한다.
  ///
  /// - Parameter request: 검색 서비스가 만든 요청이다.
  /// - Returns: 변경 없이 전달하는 요청이다.
  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  /// 주소의 마지막 경로에 따라 정상·미확인·실패 응답을 반환한다.
  override func startLoading() {
    guard
      let url = self.request.url
    else {
      self.client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }

    /// 모의 HTTP 상태와 응답 본문이다.
    let fixture: (status: Int, body: String)
    switch url.pathComponents.dropLast(2).last {
    case "incomplete":
      fixture = (200, #"{"places":[],"searchStatus":"walking_evaluation_incomplete"}"#)
    case "unavailable":
      fixture = (503, #"{"error":{"code":"walking_route_unavailable"}}"#)
    case "other-503":
      fixture = (503, #"{"error":{"code":"place_data_unavailable"}}"#)
    default:
      fixture = (200, #"{"places":[]}"#)
    }
    guard
      let response = HTTPURLResponse(
        url: url,
        statusCode: fixture.status,
        httpVersion: nil,
        headerFields: ["Content-Type": "application/json"]
      )
    else {
      self.client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
      return
    }

    self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    self.client?.urlProtocol(self, didLoad: Data(fixture.body.utf8))
    self.client?.urlProtocolDidFinishLoading(self)
  }

  /// 즉시 반환하는 모의 응답에는 취소할 작업이 없다.
  override func stopLoading() {}
}

/// 도보 검색 응답이 지도 화면의 안내 상태로 변환되는지 검증한다.
extension Checks {
  /// 세 가지 빈 검색 결과와 일반 HTTP 오류, 실패한 동일 조건 재시도를 확인한다.
  ///
  /// - Throws: 응답 구분, 안내 상태 또는 재시도 요청이 기대와 다르면 실패한다.
  static func checkWalkingSearchOutcomes() async throws {
    /// 실제 네트워크를 사용하지 않는 검색 세션의 설정이다.
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [WalkingSearchStub.self]
    /// 모의 응답을 실제 검색 서비스로 전달하는 세션이다.
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    /// 각 검증에서 그대로 유지되어야 하는 검색 조건이다.
    let request = PlaceSearchRequest.conditions(
      center: self.start,
      keyword: "카페",
      filters: .init(maxDistanceMeters: 500),
      preferences: .init(availableTime: "30_minutes", activityTypes: ["rest"])
    )

    /// 서버 응답에 대응하는 지도 안내 상태다.
    let cases: [(String, StatusBanner)] = [
      ("empty", .empty(mode: .conditions)),
      ("incomplete", .walkingEvaluationIncomplete),
      ("unavailable", .walkingRouteUnavailable(hasPreviousResults: false)),
      ("other-503", .failed(message: "검색 결과를 불러오지 못했어요", hasPreviousResults: false))
    ]

    for (path, banner) in cases {
      guard
        let endpoint = URL(string: "https://routus.test/\(path)/places/search")
      else {
        throw Failure(description: "검증 주소를 만들 수 없음")
      }

      /// 실제 응답 변환과 화면 상태 변경을 확인할 지도 모델이다.
      let model = MainMapViewModel(
        placeSearchService: URLSessionPlaceSearchService(endpoint: endpoint, session: session),
        walkingRouteService: Routes(),
        tracker: Tracker()
      )

      model.submitSearch(request)
      try await self.wait("\(path) 안내가 표시되지 않음") { model.statusBanner == banner }
      try check(!model.isResultsSheetVisible && model.visiblePlaces.isEmpty, "빈 결과에 장소가 표시됨")
      if path == "unavailable" {
        model.retrySearch()
        try check(model.searchState == .loading(request: request), "재시도에서 검색 조건이 달라짐")
        try await self.wait("재시도 결과가 표시되지 않음") { model.statusBanner == banner }
      }
    }
  }
}
