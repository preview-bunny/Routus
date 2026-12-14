import Foundation

// MARK: - Response models

nonisolated struct KakaoWalkingRouteResponse: Decodable {
  let status: String?
  let route: Route?

  struct Route: Decodable {
    let properties: Properties?
    let legs: [Leg]?
  }

  struct Properties: Decodable {
    let totalDistance: Int?
    let totalTime: Int?
  }

  struct Leg: Decodable {
    let steps: [Step]?
  }

  struct Step: Decodable {
    let path: Path?
  }

  struct Path: Decodable {
    /// `[경도, 위도]` 쌍의 배열.
    let points: [[Double]]?
  }
}

// MARK: - Service

/// 카카오맵 REST API의 도보 길찾기로 경로, 거리, 예상 시간을 조회한다.
nonisolated struct KakaoWalkingRouteService: WalkingRouteService {
  private let client: KakaoHTTPClient

  init(client: KakaoHTTPClient = KakaoHTTPClient()) {
    self.client = client
  }

  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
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
    var result: [Coordinate] = []
    for point in points where result.last != point {
      result.append(point)
    }
    return result
  }
}
