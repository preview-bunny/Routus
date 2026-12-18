import Foundation

/// 카카오모빌리티 도로 형식과 요금 처리를 실제 키 없이 검증한다.
extension Checks {
  /// 모의 응답을 자동차 서비스의 요청과 변환 과정에 전달한다.
  ///
  /// - Parameter json: 자동차 조회 결과 본문이다.
  /// - Returns: 경로 미리보기에 전달할 결과다.
  /// - Throws: 요청 값 또는 응답이 유효하지 않으면 오류를 전달한다.
  private static func drivingRoute(_ json: String) async throws -> WalkingRoute {
    /// 요청 주소와 좌표 순서를 검증하는 클라이언트다.
    let client = KakaoHTTPClient(body: Data(json.utf8), expectedPath: "/v1/directions")
    /// 실제 앱과 같은 자동차 조회 서비스다.
    let service = KakaoDrivingRouteService(client: client)
    return try await service.route(from: self.start, to: self.responseEnd)
  }

  /// 인접한 도로의 중복 좌표만 제거하고 우회로와 안내 문구를 보존한다.
  ///
  /// - Throws: 운행 경로 또는 요금이 기대값과 다르면 실패한다.
  static func checkDrivingResponse() async throws {
    /// 출발 및 도착 핀에서 조금 떨어진 두 도로의 응답이다.
    let route = try await self.drivingRoute("""
      {"routes":[{"result_code":0,"summary":{"duration":120,"distance":550,
        "fare":{"taxi":4500,"toll":0}},"sections":[
        {
          "roads":[
            {"vertexes":[127,37.0001,127,37.003]},
            {"vertexes":[127,37.003,127.003,37.0021]}
          ],
          "guides":[{"distance":315,"guidance":"우회전"}]}]}]}
      """)
    try check(route.distanceMeters == 550 && route.expectedTravelTimeSeconds == 120, "단위")
    try check(route.driving?.toll == 0 && route.driving?.taxi == 4500, "요금")
    try check(route.driving?.guides.first?.guidance == "우회전", "운전 안내")
    try check(route.coordinates.count == 3, "도로 경계 중복 제거")
    try check(route.coordinates[1] == Coordinate(latitude: 37.003, longitude: 127), "우회 지점")
    /// 자동차 경로에는 보행자용 핀 보정이나 점선을 넣지 않는다.
    let path = MapRoutePath(
      origin: self.start,
      destination: self.responseEnd,
      points: route.coordinates,
      isDriving: true
    )
    try check(path.displayPoints == route.coordinates && path.connections.isEmpty, "도로 보존")

    /// 지도 크기가 바뀐 뒤에도 우회 구간이 보이는지 확인한다.
    let viewport = WalkingViewport(
      origin: self.start,
      destination: self.responseEnd,
      points: route.coordinates,
      size: CGSize(width: 390, height: 600),
      top: 64,
      bottom: 110,
      side: 48,
      isDriving: true
    ).resized(to: CGSize(width: 320, height: 500))
    /// 표시 범위의 남서쪽 모서리다.
    let lower = viewport.bounds[0]
    /// 표시 범위의 북동쪽 모서리다.
    let upper = viewport.bounds[1]
    for point in route.coordinates {
      try check(
        (lower.latitude...upper.latitude).contains(point.latitude)
          && (lower.longitude...upper.longitude).contains(point.longitude),
        "자동차 경로 표시 범위"
      )
    }
  }

  /// 탐색 실패나 잘못된 도로 정보를 직선 경로로 표시하지 않는다.
  ///
  /// - Throws: 잘못된 결과를 수락하거나 오류 종류가 다르면 실패한다.
  static func checkDrivingFailure() async throws {
    /// 위도 없이 경도만 있는 도로 응답이다.
    let invalid = """
      {"routes":[{"result_code":0,"summary":{"duration":120,"distance":550},
        "sections":[{"roads":[{"vertexes":[127,37,127.1]}]}]}]}
      """
    /// 경로 미제공과 좌표 오류를 구분한다.
    let cases: [(String, ServiceError)] = [
      (#"{"routes":[{"result_code":104}]}"#, .noRoute),
      (invalid, .decoding)
    ]
    for (json, expected) in cases {
      do {
        _ = try await self.drivingRoute(json)
        throw Failure(description: "잘못된 자동차 경로 수락")
      } catch let error as ServiceError {
        try check(error == expected, "자동차 오류 구분")
      }
    }
  }
}
