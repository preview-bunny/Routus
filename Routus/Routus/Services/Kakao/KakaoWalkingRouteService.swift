import Foundation

// MARK: - Response models

/// 카카오 도보·자전거 길찾기 API의 공통 응답이다.
nonisolated struct KakaoWalkingRouteResponse: Decodable {
  /// 경로 조회 결과 코드. 성공은 `OK`이고 응답에 없을 수도 있다.
  let status: String?
  /// 경로 정보. 조회가 성공해야 포함된다.
  let route: Route?

  /// 도보 경로의 요약과 구간 정보.
  struct Route: Decodable {
    /// 경로의 총 거리와 총 소요 시간.
    let properties: Properties?
    /// 경로를 이루는 구간 목록.
    let legs: [Leg]?
  }

  /// 도보 경로의 총 거리와 총 소요 시간.
  struct Properties: Decodable {
    /// 총 거리(미터).
    let totalDistance: Int?
    /// 총 소요 시간(초).
    let totalTime: Int?
  }

  /// 도보 경로를 이루는 구간 한 개.
  struct Leg: Decodable {
    /// 구간 안의 안내 단계 목록.
    let steps: [Step]?
  }

  /// 도보 경로 구간 안의 안내 단계 한 개.
  struct Step: Decodable {
    /// 이 구간의 시작점에서 수행할 동작이다.
    let properties: StepProperties?
    /// 안내 단계가 지나는 좌표.
    let path: Path?
  }

  /// 도보 안내에 필요한 구간별 부가 정보다.
  struct StepProperties: Decodable {
    /// 회전이나 횡단보도 등 해당 단계의 안내 문구다.
    let guidance: String?
  }

  /// 안내 단계가 지나는 좌표 목록.
  struct Path: Decodable {
    /// `[경도, 위도]` 쌍의 배열.
    let points: [[Double]]?
  }
}

// MARK: - Service

/// 카카오맵 도보 또는 자전거 길찾기로 경로, 거리, 예상 시간을 조회한다.
nonisolated struct KakaoWalkingRouteService {
  /// 카카오맵의 공통 경로 응답을 사용하는 이동 수단이다.
  enum Mode {
    /// 보행자 경로다.
    case walking
    /// 자전거 경로다.
    case bicycle
  }

  /// 카카오 REST API를 호출하는 HTTP 클라이언트.
  private let client: KakaoHTTPClient

  /// 조회할 이동 수단이다.
  private let mode: Mode

  /// HTTP 클라이언트와 이동 수단으로 서비스를 만든다.
  ///
  /// - Parameters:
  ///   - client: 카카오 REST API 호출에 쓰는 HTTP 클라이언트다.
  ///   - mode: 경로 조회에 사용할 이동 수단이다.
  init(client: KakaoHTTPClient = KakaoHTTPClient(), mode: Mode = .walking) {
    self.mode = mode
    self.client = client
  }
}

/// 도보와 자전거 경로 조회를 구현한다.
extension KakaoWalkingRouteService: WalkingRouteService {
  /// 두 지점 사이의 선택한 이동 수단 경로를 조회한다.
  ///
  /// - Parameters:
  ///   - origin: 출발지 좌표.
  ///   - destination: 도착지 좌표.
  /// - Returns: 조회한 경로.
  /// - Throws: 요청이 실패하거나 경로가 없으면 `ServiceError`.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    /// 자전거는 기본 옵션인 자전거도로 우선으로 조회한다.
    let path: String
    switch self.mode {
    case .walking:
      path = "/v2/routing/walk"
    case .bicycle:
      path = "/v2/routing/bicycle"
    }

    /// 도보와 자전거의 공통 길찾기 응답이다.
    let response = try await self.client.decode(
      KakaoWalkingRouteResponse.self,
      path: path,
      queryItems: [
        URLQueryItem(name: "start_x", value: String(origin.longitude)),
        URLQueryItem(name: "start_y", value: String(origin.latitude)),
        URLQueryItem(name: "end_x", value: String(destination.longitude)),
        URLQueryItem(name: "end_y", value: String(destination.latitude))
      ]
    )
    return try Self.walkingRoute(from: response)
  }

  /// 도보와 자전거의 공통 응답을 앱에서 표시할 경로로 바꾼다.
  ///
  /// - Parameter response: 서버에서 받은 응답.
  /// - Returns: 선택한 이동 수단의 경로다.
  /// - Throws: 너무 멀면 `routeTooFar`, 경로를 찾지 못하면 `noRoute`.
  nonisolated static func walkingRoute(
    from response: KakaoWalkingRouteResponse
  ) throws -> WalkingRoute {
    switch response.status {
    case nil, "OK":
      break
    case "TOO_FAR_AWAY":
      throw ServiceError.routeTooFar
    default:
      throw ServiceError.noRoute
    }

    guard let route = response.route else {
      throw ServiceError.noRoute
    }

    /// 구간 경계에서 같은 점을 두 번 기록하지 않은 경로다.
    var points: [Coordinate] = []
    /// 경로의 각 단계가 시작하는 지점과 안내 문구다.
    var guidance: [Int: String] = [:]
    for step in (route.legs ?? []).flatMap({ $0.steps ?? [] }) {
      /// 유효한 첫 좌표에만 구간 안내를 붙인다.
      var isFirst = true
      for pair in step.path?.points ?? [] where pair.count >= 2 {
        /// 응답의 경도와 위도 순서를 앱 좌표로 변환한다.
        let point = Coordinate(latitude: pair[1], longitude: pair[0])
        if points.last != point { points.append(point) }
        if isFirst, let text = step.properties?.guidance, !text.isEmpty {
          guidance[points.count - 1] = text
        }
        isFirst = false
      }
    }
    guard points.count >= 2 else { throw ServiceError.noRoute }

    return WalkingRoute(
      coordinates: points,
      distanceMeters: route.properties?.totalDistance ?? 0,
      expectedTravelTimeSeconds: route.properties?.totalTime ?? 0,
      guidanceByIndex: guidance
    )
  }
}
