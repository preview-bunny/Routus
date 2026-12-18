import Foundation
import Synchronization

/// 순차 검사마다 실제 URLSession의 전송 내용을 기록하고 지정한 응답을 반환한다.
nonisolated final class ActivitySearchStub: URLProtocol, @unchecked Sendable {
  /// 한 번의 검사에 사용할 응답과 전송 기록이다.
  struct Exchange: Sendable {
    /// 반환할 HTTP 상태 코드다.
    var status = 200
    /// 기본 응답은 조건에 맞는 장소가 없는 경우다.
    var data = Data(#"{"places":[]}"#.utf8)
    /// 서비스가 보낸 HTTP 요청이다.
    var request: URLRequest?
    /// 스트림에서 읽어 둔 원본 JSON이다.
    var body: Data?
  }

  /// URLProtocol 콜백과 검사 코드의 동시 접근을 막는다.
  static let exchange = Mutex(Exchange())

  /// 이 검사 세션에서 외부 네트워크 접근을 차단한다.
  ///
  /// - Parameter request: 서비스가 보낸 요청.
  /// - Returns: 모든 요청을 직접 처리하므로 항상 참이다.
  override class func canInit(with request: URLRequest) -> Bool { true }

  /// 서비스에서 설정한 주소와 헤더를 보존한다.
  ///
  /// - Parameter request: 전송 요청.
  /// - Returns: 원본 요청.
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  /// 본문이 스트림으로 전달된 경우에도 실제 전송 바이트를 수집한다.
  ///
  /// - Returns: 전송할 JSON 데이터.
  /// - Throws: 본문이 없거나 스트림을 읽지 못하면 발생한다.
  private func readBody() throws -> Data {
    if let body = self.request.httpBody { return body }
    guard let stream = self.request.httpBodyStream else { throw URLError(.badURL) }
    stream.open()
    defer { stream.close() }
    /// 읽은 바이트를 순서대로 합친 요청 본문이다.
    var data = Data()
    /// 한 번에 최대 1024바이트를 읽는 버퍼다.
    var buffer = [UInt8](repeating: 0, count: 1024)
    while true {
      /// 이번에 읽은 바이트 수이며 0이면 끝이다.
      let count = stream.read(&buffer, maxLength: buffer.count)
      guard count >= 0 else { throw URLError(.cannotDecodeRawData) }
      if count == 0 { return data }
      data.append(contentsOf: buffer.prefix(count))
    }
  }

  /// 요청을 캡처하고 고정된 HTTP 결과를 돌려준다.
  override func startLoading() {
    do {
      /// 요청 스트림은 이 시점에 한 번만 읽을 수 있다.
      let body = try self.readBody()
      /// 이번 요청에 대응하는 모의 응답이다.
      let fixture = Self.exchange.withLock { state in
        state.request = self.request
        state.body = body
        return state
      }
      guard let url = self.request.url,
            let response = HTTPURLResponse(
              url: url,
              statusCode: fixture.status,
              httpVersion: nil,
              headerFields: ["Content-Type": "application/json"]
            ) else { throw URLError(.badServerResponse) }
      self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      self.client?.urlProtocol(self, didLoad: fixture.data)
      self.client?.urlProtocolDidFinishLoading(self)
    } catch {
      self.client?.urlProtocol(self, didFailWithError: error)
    }
  }

  /// 즉시 응답하므로 중지할 외부 작업은 없다.
  override func stopLoading() {}
}

/// 신규 조건 검색의 전송 형식을 실제 서비스 경계에서 검사한다.
extension Checks {
  /// 서울 기준 2026년 12월 22일 14시 30분에 해당하는 마감이다.
  private static let searchDeadline = Date(timeIntervalSince1970: 1797917400)

  /// 전송 검사에서 사용하는 고정 성수역 좌표다.
  private static let searchCenter = Coordinate(latitude: 37.544628, longitude: 127.055983)

  /// 외부 통신 없이 실제 인코딩과 응답 처리를 거친다.
  ///
  /// - Parameters:
  ///   - preferences: 검증할 추천 조건.
  ///   - budget: 1인 예산 상한(원). 없으면 제한을 두지 않는다.
  ///   - fixture: 모의 HTTP 응답.
  /// - Returns: 실제 서비스가 해석한 결과.
  /// - Throws: 요청 또는 응답 처리에 실패하면 발생한다.
  private static func sendActivitySearch(
    _ preferences: RecommendationPreferences,
    budget: Int? = nil,
    fixture: ActivitySearchStub.Exchange = .init()
  ) async throws -> PlaceSearchResponse {
    ActivitySearchStub.exchange.withLock { $0 = fixture }
    guard let url = URL(string: "https://routus.test/places/search") else {
      throw Failure(description: "검색 주소 오류")
    }
    /// 검사 전용 프로토콜을 이 세션에만 등록한다.
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ActivitySearchStub.self]
    /// 검사가 끝나면 폐기하는 임시 세션이다.
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    return try await URLSessionPlaceSearchService(endpoint: url, session: session).search(
      .conditions(
        center: self.searchCenter,
        keyword: nil,
        filters: .init(maxDistanceMeters: 500, maxBudgetKRWPerPerson: budget),
        preferences: preferences
      )
    )
  }

  /// HTTP 기본값과 검색 조건별 JSON 전체를 비교한다.
  ///
  /// - Parameters:
  ///   - preferences: 앱이 구성한 추천 조건.
  ///   - expected: 서버가 기대하는 추천 조건 JSON.
  ///   - budget: 선택한 1인 예산 상한(원).
  /// - Throws: 요청 키나 값이 계약과 다르면 실패한다.
  private static func verifySearchBody(
    _ preferences: RecommendationPreferences,
    expected: [String: Any],
    budget: Int? = nil
  ) async throws {
    _ = try await self.sendActivitySearch(preferences, budget: budget)
    /// 해당 요청의 전송 내용을 복사한다.
    let exchange = ActivitySearchStub.exchange.withLock { $0 }
    guard let request = exchange.request, let data = exchange.body else {
      throw Failure(description: "전송 기록 누락")
    }
    try check(request.httpMethod == "POST", "검색 메서드")
    try check(request.url?.absoluteString == "https://routus.test/places/search", "검색 주소")
    try check(request.value(forHTTPHeaderField: "Content-Type") == "application/json", "본문 형식")
    /// 예산 미지정은 키를 생략하고 무료는 0으로 유지한다.
    var filters = ["maxDistanceMeters": 500]
    filters["maxBudgetKRWPerPerson"] = budget
    /// 순서와 공백에 관계없이 키 누락과 불필요한 전송을 검사한다.
    let body = try JSONSerialization.jsonObject(with: data) as? NSDictionary
    try check(body == [
      "mode": "conditions",
      "center": ["latitude": 37.544628, "longitude": 127.055983],
      "filters": filters,
      "recommendationPreferences": expected
    ] as NSDictionary, "전송 본문 불일치 \(String(decoding: data, as: UTF8.self))")
  }

  /// 모든 허용 분 값과 기존 상한 없는 시간 코드가 분리되는지 검사한다.
  ///
  /// - Throws: 시간 표현이나 마감 시각이 변경되면 실패한다.
  static func checkSearchMinuteRequests() async throws {
    for minutes in stride(from: 5, through: 180, by: 5) {
      try await self.verifySearchBody(
        .init(availableMinutes: minutes, deadline: self.searchDeadline),
        expected: ["availableMinutes": minutes, "deadline": "2026-12-22T05:30:00Z"]
      )
    }
    try await self.verifySearchBody(
      .init(availableTime: "two_hours_or_more"),
      expected: ["availableTime": "two_hours_or_more"]
    )
  }

  /// 취향 제공 여부와 포함·제외 목록, 재요청에서 유지하는 마감을 확인한다.
  ///
  /// - Throws: 생략과 빈 값이 섞이거나 조건이 누락되면 실패한다.
  static func checkSearchPreferenceRequests() async throws {
    /// 저장한 곳에서 무료 활동을 검색하되 일부 장소는 이미 본 상태다.
    var input = RecommendationPreferences(
      availableMinutes: 30,
      deadline: self.searchDeadline,
      activityTypes: ["rest", "walk"],
      preferIndoor: true,
      preferredActivityTypes: ["culture", "food"],
      includedPlaceIDs: ["a", "b"],
      excludedPlaceIDs: ["a"]
    )
    /// 겹치는 ID는 그대로 보내고 제외 우선 처리는 서버에서 한다.
    var expected: [String: Any] = [
      "availableMinutes": 30, "deadline": "2026-12-22T05:30:00Z",
      "activityTypes": ["rest", "walk"], "preferIndoor": true,
      "preferredActivityTypes": ["culture", "food"],
      "includedPlaceIDs": ["a", "b"], "excludedPlaceIDs": ["a"]
    ]
    try await self.verifySearchBody(input, expected: expected, budget: 0)
    input.preferredActivityTypes = nil
    input.includedPlaceIDs = []
    input.excludedPlaceIDs = ["a", "b"]
    expected.removeValue(forKey: "preferredActivityTypes")
    expected["includedPlaceIDs"] = [String]()
    expected["excludedPlaceIDs"] = ["a", "b"]
    try await self.verifySearchBody(input, expected: expected, budget: 5000)
  }

  /// 서버가 거부하는 시간 조합과 과도한 기기 선호가 전송되지 않는지 확인한다.
  ///
  /// - Throws: 잘못된 조건이 네트워크로 전달되거나 다른 오류로 처리되면 실패한다.
  static func checkInvalidActivityRequests() async throws {
    /// 신규 추천 필드가 있으면 분과 마감이 필요하고 구형 코드는 허용되지 않는다.
    let invalid: [RecommendationPreferences] = [
      .init(availableTime: "30_minutes", availableMinutes: 30, deadline: self.searchDeadline),
      .init(availableMinutes: 30),
      .init(deadline: self.searchDeadline),
      .init(preferIndoor: true),
      .init(includedPlaceIDs: []),
      .init(excludedPlaceIDs: ["a"]),
      .init(preferredActivityTypes: ["rest"]),
      .init(availableMinutes: 0, deadline: self.searchDeadline),
      .init(availableMinutes: 31, deadline: self.searchDeadline),
      .init(availableMinutes: 185, deadline: self.searchDeadline),
      .init(
        availableMinutes: 30,
        deadline: self.searchDeadline,
        preferredActivityTypes: ["walk", "culture", "rest"]
      )
    ]
    for input in invalid {
      do {
        _ = try await self.sendActivitySearch(input)
        throw Failure(description: "잘못된 추천 조건이 전송됨 \(input)")
      } catch PlaceSearchError.invalidRequest {
        try check(ActivitySearchStub.exchange.withLock { $0.request == nil }, "요청 전 차단")
      }
    }
  }
}
