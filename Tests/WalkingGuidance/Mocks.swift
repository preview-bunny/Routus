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
      if let result = self.results.removeValue(forKey: index) {
        return try result.get()
      }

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
