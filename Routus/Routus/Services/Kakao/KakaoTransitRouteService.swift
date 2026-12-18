import Foundation

/// 카카오맵 대중교통 경로 조회 결과다.
nonisolated private struct TransitResponse: Decodable {
  /// 경로 탐색 상태 코드다.
  let status: String
  /// 탐색 성공 시 제공되는 경로들이다.
  let routes: [Route]?

  /// 대중교통 경로 하나의 총량과 구간들이다.
  struct Route: Decodable {
    /// 소요 시간과 요금 등 전체 요약이다.
    let properties: Summary
    /// 이동 순서대로 정렬된 구간이다.
    let steps: [Step]
  }

  /// 환승과 도보 이동을 포함한 요약이다.
  struct Summary: Decodable {
    /// 전체 거리(미터)다.
    let totalDistance: Int
    /// 전체 시간(초)이다.
    let totalTime: Int
    /// 환승 횟수다.
    let transfers: Int
    /// 교통 요금이다.
    let fare: Fare?
  }

  /// 고정 요금 또는 노선별 요금 범위다.
  struct Fare: Decodable {
    /// 단일 요금(원)이다.
    let value: Int?
    /// 최소 요금(원)이다.
    let min: Int?
    /// 최대 요금(원)이다.
    let max: Int?

    /// 유효한 요금만 범위로 변환하고 정보가 없으면 nil을 반환한다.
    var range: ClosedRange<Int>? {
      if let value = self.value, value >= 0 { return value...value }
      guard let low = self.min, let high = self.max, low >= 0, low <= high else { return nil }
      return low...high
    }
  }

  /// 노선 구간과 실제 경로 좌표다.
  struct Step: Decodable {
    /// 이동 수단과 승하차 정보다.
    let properties: Info
    /// 지도에 그릴 좌표다.
    let path: Path?
  }

  /// 승하차와 도보 환승 정보다.
  struct Info: Decodable {
    /// 이동 수단 코드다.
    let type: String
    /// 승하차 및 이동 문구다.
    let guidance: String?
    /// 구간 거리(미터)다.
    let distance: Int
    /// 구간 소요 시간(초)이다.
    let time: Int
    /// 정류장 목록이다.
    let stops: [Named]?
    /// 탑승 가능한 노선 목록이다.
    let vehicles: [Named]?
  }

  /// 정류장 또는 노선의 표시 이름이다.
  struct Named: Decodable {
    /// 사용자에게 보여 줄 이름이다.
    let name: String
  }

  /// 구간의 지도 경로다.
  struct Path: Decodable {
    /// 경도와 위도 순서의 좌표 쌍이다.
    let points: [[Double]]
  }
}

/// 버스와 지하철을 조합한 경로를 한 번에 조회한다.
nonisolated struct KakaoTransitRouteService {
  /// 카카오맵 요청과 오류 변환을 담당한다.
  private let client: KakaoHTTPClient

  /// 대중교통 조회에 사용할 클라이언트를 설정한다.
  ///
  /// - Parameter client: 카카오맵 HTTP 클라이언트다.
  init(client: KakaoHTTPClient = KakaoHTTPClient()) {
    self.client = client
  }
}

/// 대중교통 경로 조회를 구현한다.
extension KakaoTransitRouteService: RouteOptionsService {
  /// 지도와 상세에 사용할 후보를 제공자 순서대로 반환한다.
  ///
  /// - Parameters:
  ///   - origin: 출발 좌표다.
  ///   - destination: 도착 좌표다.
  /// - Returns: 표시 가능한 모든 대중교통 경로다.
  /// - Throws: 요청 실패 또는 표시 가능한 경로가 없을 때 오류를 전달한다.
  func routes(from origin: Coordinate, to destination: Coordinate) async throws -> [WalkingRoute] {
    /// 좌표는 경도와 위도를 나누어 전달한다.
    let response = try await self.client.decode(
      TransitResponse.self,
      path: "/v2/routing/publictraffic",
      queryItems: [
        URLQueryItem(name: "start_x", value: String(origin.longitude)),
        URLQueryItem(name: "start_y", value: String(origin.latitude)),
        URLQueryItem(name: "end_x", value: String(destination.longitude)),
        URLQueryItem(name: "end_y", value: String(destination.latitude))
      ]
    )
    try Task.checkCancellation()
    switch response.status {
    case "NO_RESULTS", "STARTNODES_NULL", "ENDNODES_NULL", "EQUAL_POINTS":
      throw ServiceError.noRoute
    case "OK":
      break
    default:
      throw ServiceError.decoding
    }
    guard let routes = response.routes else { throw ServiceError.decoding }
    guard !routes.isEmpty else { throw ServiceError.noRoute }
    /// 일부 후보의 좌표가 잘못된 경우 나머지 경로는 유지한다.
    let options = routes.compactMap(Self.convert)
    guard !options.isEmpty else { throw ServiceError.decoding }
    return options
  }

  /// 불완전한 구간을 건너뛰어 두 지점을 직선으로 연결하지 않도록 후보 전체를 검증한다.
  ///
  /// - Parameter route: 서버에서 받은 후보 하나다.
  /// - Returns: 지도에 표시할 경로이며 유효하지 않으면 nil이다.
  nonisolated private static func convert(_ route: TransitResponse.Route) -> WalkingRoute? {
    /// 경로 전체에 대한 서버 요약이다.
    let summary = route.properties
    guard summary.totalDistance > 0, summary.totalTime > 0,
      summary.transfers >= 0 else { return nil }

    /// 구간 경계의 중복만 제거한 전체 경로다.
    var points: [Coordinate] = []
    /// 환승 도보를 포함하는 상세 안내다.
    var steps: [TransitDetails.Step] = []
    for step in route.steps {
      /// 현재 구간의 교통 정보다.
      let info = step.properties
      guard let kind = TransitDetails.Kind(rawValue: info.type),
        let path = step.path, !path.points.isEmpty,
        info.distance >= 0, info.time >= 0 else { return nil }
      for pair in path.points {
        guard pair.count >= 2, (-180...180).contains(pair[0]),
          (-90...90).contains(pair[1]) else { return nil }
        /// 경도와 위도를 앱 좌표로 변환한 결과다.
        let point = Coordinate(latitude: pair[1], longitude: pair[0])
        if point != points.last { points.append(point) }
      }
      steps.append(
        TransitDetails.Step(
          kind: kind,
          guidance: info.guidance ?? "",
          distance: info.distance,
          time: info.time,
          stops: info.stops?.map(\.name) ?? [],
          vehicles: info.vehicles?.map(\.name) ?? []
        )
      )
    }
    guard points.count >= 2, steps.contains(where: { $0.kind != .walking }) else { return nil }
    return WalkingRoute(
      coordinates: points,
      distanceMeters: summary.totalDistance,
      expectedTravelTimeSeconds: summary.totalTime,
      transit: TransitDetails(
        transfers: summary.transfers,
        fare: summary.fare?.range,
        steps: steps
      )
    )
  }
}
