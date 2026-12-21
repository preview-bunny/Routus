import Foundation

/// AWS에서 조회한 도보·자전거·자동차 경로를 기존 지도 모델로 변환한다.
nonisolated struct URLSessionRouteService {
  /// 앱이 요청할 수 있는 이동 수단이다.
  enum Mode: String, Codable, Sendable {
    /// 도보 미리보기와 실제 안내에 사용한다.
    case walking
    /// 자전거 미리보기에 사용한다.
    case bicycle
    /// 자동차 경로와 요금 미리보기에 사용한다.
    case driving
  }

  /// 경로 조회에 필요한 최소 입력이다.
  private struct Request: Encodable {
    /// 선택한 이동 수단이다.
    let mode: Mode
    /// 출발 좌표다.
    let origin: Coordinate
    /// 도착 좌표다.
    let destination: Coordinate
  }

  /// 단일 경로를 포함한 서버 응답이다.
  private struct Response: Decodable {
    /// 서버가 확인한 경로 목록이다.
    let routes: [Route]
  }

  /// 경로의 특정 좌표에서 시작하는 안내다.
  private struct Guidance: Decodable {
    /// 0부터 시작하는 경로 좌표 순번이다.
    let coordinateIndex: Int
    /// 화면에 표시할 안내 문구다.
    let text: String
  }

  /// 서버가 정리한 경로의 선과 안내 정보다.
  private struct Route: Decodable {
    /// 서버가 조회한 이동 수단이다.
    let mode: Mode
    /// 총 이동 거리(미터)다.
    let distanceMeters: Int
    /// 예상 이동 시간(초)이다.
    let expectedTravelTimeSeconds: Int
    /// 경도와 위도 순서의 좌표 목록이다.
    let coordinates: [[Double]]
    /// 좌표별 안내 목록이다.
    let guidance: [Guidance]
    /// 자동차 경로에서만 제공하는 요금과 운전 안내다.
    let driving: DrivingDetails?
  }

  /// 이 서비스가 조회할 이동 수단이다.
  private let mode: Mode
  /// 지역 검색과 같은 AWS 서버에 요청한다.
  private let client: RoutusAPIClient

  /// 이동 수단별 서비스 인스턴스를 구성한다.
  ///
  /// - Parameters:
  ///   - mode: 조회할 이동 수단이다.
  ///   - baseURL: 배포 단계까지 포함한 AWS 주소다.
  ///   - session: 요청에 사용할 세션이다.
  init(
    mode: Mode = .walking,
    baseURL: URL? = RoutusAPI.baseURL,
    session: URLSession = .shared
  ) {
    self.mode = mode
    self.client = RoutusAPIClient(baseURL: baseURL, session: session)
  }
}

/// 이동 수단과 출발지에 맞는 경로를 조회한다.
nonisolated extension URLSessionRouteService: WalkingRouteService {
  /// 실제 경로 한 건을 요청해 지도에 사용할 좌표와 안내를 반환한다.
  ///
  /// - Parameters:
  ///   - origin: 사용자가 선택한 출발점이다.
  ///   - destination: 길찾기 목적지다.
  /// - Returns: 출발점부터 도착점 순으로 정리한 경로다.
  /// - Throws: 취소, 잘못된 입력, 통신 실패 또는 경로 형식 오류가 발생하면 던진다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    try Task.checkCancellation()

    guard
      origin.isRoutePoint,
      destination.isRoutePoint,
      origin != destination
    else {
      throw ServiceError.noRoute
    }

    /// 이동 수단과 두 지점만 전송한다.
    let body = Request(mode: self.mode, origin: origin, destination: destination)

    /// 요청한 이동 수단과 같은 경로만 사용한다.
    let response: Response = try await self.client.post("routes/search", body: body)

    guard
      response.routes.count == 1,
      let route = response.routes.first,
      route.mode == self.mode,
      route.distanceMeters >= 0,
      route.expectedTravelTimeSeconds >= 0,
      route.coordinates.count >= 2
    else {
      throw ServiceError.decoding
    }

    if self.mode == .driving {
      guard
        let details = route.driving,
        route.distanceMeters > 0,
        route.guidance.isEmpty,
        details.guides.allSatisfy({ $0.distance >= 0 })
      else {
        throw ServiceError.decoding
      }
    } else if route.driving != nil {
      throw ServiceError.decoding
    }

    /// 서버 순번과 일치하도록 잘못된 좌표가 있으면 변환을 중단한다.
    let points = try route.coordinates.map { pair in
      try Task.checkCancellation()

      guard
        pair.count == 2
      else {
        throw ServiceError.decoding
      }

      /// 경도, 위도 배열을 지도 좌표로 옮긴다.
      let point = Coordinate(latitude: pair[1], longitude: pair[0])
      guard
        point.isRoutePoint
      else {
        throw ServiceError.decoding
      }

      return point
    }

    /// 좌표 순번이 중복되거나 범위를 벗어나면 안내를 시작하지 않는다.
    var guidance: [Int: String] = [:]
    for item in route.guidance {
      guard
        points.indices.contains(item.coordinateIndex),
        guidance[item.coordinateIndex] == nil,
        !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        throw ServiceError.decoding
      }

      guidance[item.coordinateIndex] = item.text
    }
    return WalkingRoute(
      coordinates: points,
      distanceMeters: route.distanceMeters,
      expectedTravelTimeSeconds: route.expectedTravelTimeSeconds,
      guidanceByIndex: guidance,
      driving: route.driving
    )
  }
}

/// 단일 경로와 대중교통 후보의 좌표 검증 기준을 공유한다.
extension Coordinate {
  /// 위도와 경도가 지도에 표시할 수 있는 범위인지 확인한다.
  nonisolated var isRoutePoint: Bool {
    return (-90...90).contains(self.latitude) && (-180...180).contains(self.longitude)
  }
}
