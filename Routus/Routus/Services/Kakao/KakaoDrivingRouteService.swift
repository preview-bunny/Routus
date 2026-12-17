import Foundation

/// 카카오모빌리티 자동차 길찾기 응답에서 표시할 정보만 읽는다.
nonisolated private struct DrivingResponse: Decodable {
  /// 추천 순서대로 정렬된 경로 후보들이다.
  let routes: [Route]

  /// 탐색 실패 시 요약과 구간이 생략되는 경로다.
  struct Route: Decodable {
    /// 정상 탐색은 0이다.
    let resultCode: Int
    /// 전체 이동 정보다.
    let summary: Summary?
    /// 운행 순서로 정렬된 구간이다.
    let sections: [Section]?
  }

  /// 운행 시간과 거리, 요금 정보다.
  struct Summary: Decodable {
    /// 전체 길이(미터)다.
    let distance: Int
    /// 예상 운행 시간(초)이다.
    let duration: Int
    /// 경로에 따른 요금이다.
    let fare: Fare?
  }

  /// 운행에 필요한 예상 비용이다.
  struct Fare: Decodable {
    /// 통행료(원)다.
    let toll: Int?
    /// 택시 예상 요금(원)이다.
    let taxi: Int?
  }

  /// 구간별 도로 목록과 회전 안내다.
  struct Section: Decodable {
    /// 경로를 이루는 도로들이다.
    let roads: [Road]?
    /// 제공자가 알려 준 실제 운전 안내 문구다.
    let guides: [DrivingDetails.Guide]?
  }

  /// 지도에 그릴 하나의 도로다.
  struct Road: Decodable {
    /// 경도와 위도가 번갈아 들어 있는 좌표 배열이다.
    let vertexes: [Double]
  }
}

/// 도보와 별도로 자동차 추천 경로를 조회한다.
nonisolated struct KakaoDrivingRouteService {
  /// 인증과 오류 처리를 담당하는 클라이언트다.
  private let client: KakaoHTTPClient

  /// 자동차 길찾기 클라이언트를 설정한다.
  ///
  /// - Parameter client: 자동차 경로를 요청할 HTTP 클라이언트다.
  init(client: KakaoHTTPClient = KakaoHTTPClient()) {
    self.client = client
  }
}

/// 자동차 경로 조회를 구현한다.
extension KakaoDrivingRouteService: WalkingRouteService {
  /// 두 지점 사이의 추천 도로와 예상 운행 비용을 조회한다.
  ///
  /// - Parameters:
  ///   - origin: 차량 출발 좌표다.
  ///   - destination: 차량 도착 좌표다.
  /// - Returns: 운전 안내와 요금을 포함한 지도 미리보기 경로다.
  /// - Throws: 통신 실패, 탐색 실패 또는 도로 좌표 오류를 전달한다.
  func route(from origin: Coordinate, to destination: Coordinate) async throws -> WalkingRoute {
    /// 출발과 도착 좌표를 경도, 위도 순서로 요청한다.
    let response = try await self.client.decode(
      DrivingResponse.self,
      path: "/v1/directions",
      queryItems: [
        URLQueryItem(name: "origin", value: "\(origin.longitude),\(origin.latitude)"),
        URLQueryItem(
          name: "destination",
          value: "\(destination.longitude),\(destination.latitude)"
        ),
        URLQueryItem(name: "summary", value: "false")
      ]
    )
    guard let route = response.routes.first(where: { $0.resultCode == 0 }),
      let summary = route.summary, let sections = route.sections,
      summary.distance > 0, summary.duration >= 0 else { throw ServiceError.noRoute }

    /// 인접 도로가 공유하는 경계점만 제거해 우회 구간을 보존한다.
    var points: [Coordinate] = []
    for section in sections {
      try Task.checkCancellation()
      guard let roads = section.roads, !roads.isEmpty else { throw ServiceError.noRoute }
      for road in roads {
        /// 한 도로의 경도와 위도 쌍이다.
        let values = road.vertexes
        guard !values.isEmpty, values.count.isMultiple(of: 2) else { throw ServiceError.decoding }
        for index in stride(from: 0, to: values.count, by: 2) {
          /// 지도 좌표로 변환한 도로 위의 지점이다.
          let point = Coordinate(latitude: values[index + 1], longitude: values[index])
          guard (-90...90).contains(point.latitude), (-180...180).contains(point.longitude) else {
            throw ServiceError.decoding
          }
          if points.last != point { points.append(point) }
        }
      }
    }
    guard points.count >= 2 else { throw ServiceError.noRoute }

    return WalkingRoute(
      coordinates: points,
      distanceMeters: summary.distance,
      expectedTravelTimeSeconds: summary.duration,
      driving: DrivingDetails(
        toll: summary.fare?.toll,
        taxi: summary.fare?.taxi,
        guides: sections.flatMap { $0.guides ?? [] }
      )
    )
  }
}
