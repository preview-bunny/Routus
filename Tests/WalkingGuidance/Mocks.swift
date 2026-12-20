import Foundation

/// 검색 횟수를 기록하고 정해진 순서로 장소를 반환한다.
final class Search {
  /// 검색을 실행한 횟수다.
  var count: Int { self.requests.count }
  /// 서비스에 전달된 요청을 순서대로 기록한다.
  private(set) var requests: [PlaceSearchRequest] = []
  /// 준비한 검색 결과다.
  var places: [Place] = []
  /// 장소만 내려주는 응답을 재현할지 나타낸다.
  var recommendationUnavailable = false
  /// 상세 설명을 지원하는 검색을 재현할 때만 설정한다.
  var recommendationDetailService: (any RecommendationDetailService)?
  /// 서버가 발급하는 서명된 검색 요약을 대신한다.
  var detailContext: RecommendationDetailContext?
}

/// 검색 서비스의 호출 횟수와 목록 순서를 검증한다.
extension Search: PlaceSearchService {
  /// 입력한 조건과 관계없이 같은 목록을 반환한다.
  ///
  /// - Parameter request: 지도에서 전달한 검색 조건이다.
  /// - Returns: 미리 지정한 장소 목록이다.
  func search(_ request: PlaceSearchRequest) async -> PlaceSearchResponse {
    self.requests.append(request)
    return PlaceSearchResponse(
      places: self.places,
      recommendationUnavailable: self.recommendationUnavailable,
      detailContext: self.detailContext
    )
  }
}

/// 위치 센서 대신 테스트 좌표를 전달한다.
final class Tracker {
  /// 추적 중일 때만 존재하는 위치 수신 함수다.
  var send: ((Result<WalkingFix, LocationError>) -> Void)?
  /// 안내 화면의 방향 수신 함수다.
  var sendHeading: ((Double?) -> Void)?
}

/// 위치 추적의 시작과 종료를 재현한다.
extension Tracker: WalkingLocationTracking {
  /// 위치 전달을 시작한다.
  ///
  /// - Parameter receive: 모의 위치를 받을 함수다.
  func start(_ receive: @escaping (Result<WalkingFix, LocationError>) -> Void) {
    self.send = receive
  }

  /// 모의 방향 센서의 수신 함수를 저장한다.
  ///
  /// - Parameter receive: 모의 기기 방향을 받을 함수다.
  func observeHeading(_ receive: @escaping (Double?) -> Void) {
    self.sendHeading = receive
  }

  /// 위치 및 방향 전달을 중단한다.
  func stop() {
    self.send = nil
    self.sendHeading = nil
  }
}

/// 네트워크 대신 지정한 응답을 디코딩한다.
nonisolated struct KakaoHTTPClient {
  /// 실제 서버에 전송하지 않고 읽을 응답이다.
  var body = Data()
  /// 이동 수단에 맞게 요청해야 하는 경로다.
  var expectedPath = "/v2/routing/walk"

  /// 요청 경로와 좌표 순서를 확인한 뒤 준비된 데이터를 읽는다.
  ///
  /// - Parameters:
  ///   - type: 서비스가 기대하는 응답 타입이다.
  ///   - path: 이동 수단별 조회 경로다.
  ///   - queryItems: 출발지와 도착지의 경위도다.
  /// - Returns: 변환된 응답이다.
  /// - Throws: 요청 값이나 응답 형식이 맞지 않으면 실패한다.
  func decode<T: Decodable>(
    _ type: T.Type,
    path: String,
    queryItems: [URLQueryItem]
  ) async throws -> T {
    /// 항목 순서와 무관하게 비교할 요청 값이다.
    let items = queryItems.map { "\($0.name)=\($0.value ?? "")" }
    /// 자동차는 두 좌표를 각각 경도와 위도가 담긴 한 항목으로 전송한다.
    let expected = self.expectedPath == "/v1/directions"
      ? ["destination=127.003,37.002", "origin=127.0,37.0", "summary=false"]
      : ["end_x=127.003", "end_y=37.002", "start_x=127.0", "start_y=37.0"]
    guard path == self.expectedPath, items.sorted() == expected else {
      throw Failure(description: "조회 경로나 출발·도착 경위도가 다릅니다.")
    }
    /// 앱의 공통 HTTP 클라이언트와 같은 키 변환 규칙을 사용한다.
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(type, from: self.body)
  }
}

/// 응답 순서를 제어하고 요청 좌표를 기록한다.
actor Routes {
  /// 요청이 들어온 순서대로 저장한 좌표 쌍이다.
  private(set) var requests: [(Coordinate, Coordinate)] = []
  /// 요청 번호별로 준비한 응답이다.
  private var results: [Int: Result<WalkingRoute, ServiceError>] = [:]
}

/// 도보 경로 서비스의 비동기 요청을 재현한다.
extension Routes: WalkingRouteService {
  /// 취소된 요청에도 지연 응답을 전달한다.
  ///
  /// - Parameters:
  ///   - origin: 출발 좌표다.
  ///   - destination: 도착 좌표다.
  /// - Returns: 지정된 도보 경로다.
  /// - Throws: 실패를 지정했거나 제한 시간 안에 응답이 없으면 실패한다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    /// 이번 요청을 식별하는 순번이다.
    let index = self.requests.count
    self.requests.append((origin, destination))
    /// 테스트 실패 시 대기를 끝내는 시각이다.
    let deadline = ContinuousClock.now + .seconds(3)
    while .now < deadline {
      if let result = self.results.removeValue(forKey: index) { return try result.get() }
      await Task.yield()
    }
    throw Failure(description: "모의 응답 대기 시간 초과")
  }

  /// 지정한 순번의 요청에 응답한다.
  ///
  /// - Parameters:
  ///   - index: 0부터 시작하는 요청 순번이다.
  ///   - result: 전달할 성공 또는 실패 응답이다.
  func respond(_ index: Int, with result: Result<WalkingRoute, ServiceError>) {
    self.results[index] = result
  }
}
