import Foundation

// MARK: - Response models

/// 카카오 도보 길찾기 API의 응답 본문.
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
    /// 안내 단계가 지나는 좌표.
    let path: Path?
  }

  /// 안내 단계가 지나는 좌표 목록.
  struct Path: Decodable {
    /// `[경도, 위도]` 쌍의 배열.
    let points: [[Double]]?
  }
}

// MARK: - Service

/// 카카오맵 REST API의 도보 길찾기로 경로, 거리, 예상 시간을 조회한다.
nonisolated struct KakaoWalkingRouteService: WalkingRouteService {
  /// 카카오 REST API를 호출하는 HTTP 클라이언트.
  private let client: KakaoHTTPClient

  /// HTTP 클라이언트로 서비스를 만든다.
  ///
  /// - Parameter client: 카카오 REST API 호출에 쓰는 HTTP 클라이언트.
  init(client: KakaoHTTPClient = KakaoHTTPClient()) {
    self.client = client
  }

  /// 두 지점 사이의 도보 경로를 조회한다.
  ///
  /// - Parameters:
  ///   - origin: 출발지 좌표.
  ///   - destination: 도착지 좌표.
  /// - Returns: 조회한 도보 경로.
  /// - Throws: 요청이 실패하거나 경로가 없으면 `ServiceError`.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    /// 카카오 도보 길찾기 응답.
    let response = try await self.client.decode(
      KakaoWalkingRouteResponse.self,
      path: "/v2/routing/walk",
      queryItems: [
        URLQueryItem(name: "start_x", value: String(origin.longitude)),
        URLQueryItem(name: "start_y", value: String(origin.latitude)),
        URLQueryItem(name: "end_x", value: String(destination.longitude)),
        URLQueryItem(name: "end_y", value: String(destination.latitude))
      ]
    )
    return try Self.walkingRoute(from: response)
  }

  /// 카카오 응답을 도보 경로로 바꾼다.
  ///
  /// - Parameter response: 서버에서 받은 응답.
  /// - Returns: 도보 경로.
  /// - Throws: 너무 멀면 `routeTooFar`, 경로를 찾지 못하면 `noRoute`.
  static func walkingRoute(from response: KakaoWalkingRouteResponse) throws -> WalkingRoute {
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

    /// 모든 안내 단계의 좌표를 이은 목록.
    let points = (route.legs ?? [])
      .flatMap { $0.steps ?? [] }
      .flatMap { $0.path?.points ?? [] }
      .compactMap { pair -> Coordinate? in
        guard pair.count >= 2 else {
          return nil
        }
        return Coordinate(latitude: pair[1], longitude: pair[0])
      }

    guard points.count >= 2 else {
      throw ServiceError.noRoute
    }

    return WalkingRoute(
      coordinates: Self.removingConsecutiveDuplicates(points),
      distanceMeters: route.properties?.totalDistance ?? 0,
      expectedTravelTimeSeconds: route.properties?.totalTime ?? 0
    )
  }

  /// 단계 경계에서 겹치는 좌표를 제거한다.
  private static func removingConsecutiveDuplicates(_ points: [Coordinate]) -> [Coordinate] {
    /// 중복을 제거한 좌표 목록.
    var result: [Coordinate] = []
    for point in points where result.last != point {
      result.append(point)
    }
    return result
  }
}
