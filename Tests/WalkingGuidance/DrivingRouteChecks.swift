import Foundation

/// AWS 경로 응답과 자동차 표시 동작을 외부 호출 없이 검증한다.
extension Checks {
  /// Lambda 검사에서도 사용하는 자동차 응답 예시를 읽는다.
  ///
  /// - Returns: 요금과 운전 안내가 포함된 JSON이다.
  /// - Throws: 파일을 읽을 수 없을 때 실패한다.
  private static func drivingSample() throws -> String {
    return try String(
      contentsOfFile: "../../Tests/WalkingGuidance/driving-route.json",
      encoding: .utf8
    )
  }

  /// 지명이나 거리가 포함된 운전 안내도 실제 방향에 맞는 아이콘을 사용한다.
  ///
  /// - Throws: 안내 문구에 대응하는 시스템 이미지 이름이 기대값과 다르면 실패한다.
  static func checkDrivingSymbols() async throws {
    /// 도보와 자전거의 공통 아이콘 및 자동차 전용 진입 안내 예시다.
    let cases = [
      ("출발지", "location.circle.fill"),
      ("유턴", "arrow.uturn.down"),
      ("U턴", "arrow.uturn.down"),
      ("화양사거리 방면으로 우회전", "arrow.turn.up.right"),
      ("성동교 왕십리역 방면으로 좌회전", "arrow.turn.up.left"),
      ("직진", "arrow.up"),
      ("오른쪽 2시 방향", "arrow.up.right"),
      ("왼쪽 10시 방향", "arrow.up.left"),
      ("목적지", "flag.checkered"),
      ("요금소", "car.fill")
    ]

    for (text, expected) in cases {
      /// 경로 상세에서 사용하는 자동차 구간이다.
      let guide = DrivingDetails.Guide(distance: 0, guidance: text)
      try check(guide.symbolName == expected, text)
    }
  }

  /// 자동차 상세에서 중복 출발지만 생략하고 첫 회전과 목적지는 유지한다.
  ///
  /// - Throws: 출발지 외의 안내가 누락되거나 원본이 변경되면 실패한다.
  static func checkDrivingDeparture() async throws {
    /// 출발지 다음에 표시할 실제 구간 안내다.
    let steps = [
      DrivingDetails.Guide(distance: 403, guidance: "유턴"),
      DrivingDetails.Guide(distance: 315, guidance: "우회전"),
      DrivingDetails.Guide(distance: 276, guidance: "목적지")
    ]

    /// 출발지 안내가 포함된 응답과 생략된 응답을 모두 확인한다.
    let origin = DrivingDetails.Guide(distance: 0, guidance: "출발지")
    for guides in [[origin] + steps, steps] {
      /// 화면용 안내와 비교할 원본 응답이다.
      let details = DrivingDetails(toll: 0, taxi: 4900, guides: guides)
      try check(details.displayGuides == steps, "출발지만 생략하고 목적지 유지")
      try check(details.guides == guides, "원본 안내 유지")
    }
  }

  /// 인접한 도로의 중복 좌표만 제거하고 우회로와 안내 문구를 보존한다.
  ///
  /// - Throws: 운행 경로 또는 요금이 기대값과 다르면 실패한다.
  static func checkDrivingResponse() async throws {
    /// 출발 및 도착 핀에서 조금 떨어진 두 도로의 응답이다.
    let route = try await self.decode(self.drivingSample(), mode: .driving)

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
      mode: .driving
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
      mode: .driving
    )
      .resized(to: CGSize(width: 320, height: 500))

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

  /// 요금이 없는 경로와 무료 통행 구간을 구분한다.
  ///
  /// - Throws: 요금이 임의로 채워지거나 빈 안내가 경로를 막으면 실패한다.
  static func checkDrivingFares() async throws {
    for toll in [nil, 0, 2400] as [Int?] {
      /// 통행료만 제공되거나 모든 요금이 누락된 응답이다.
      let fare = toll.map { #""toll":\#($0),"# } ?? ""

      /// 안내 목록이 없어도 도로 자체는 표시할 수 있다.
      let json = """
        {"routes":[{"mode":"driving","distanceMeters":550,"expectedTravelTimeSeconds":120,
        "coordinates":[[127,37],[127.003,37.002]],"guidance":[],
        "driving":{\(fare)"guides":[]}}]}
        """

      /// 지도 화면에 전달되는 자동차 경로다.
      let route = try await self.decode(json, mode: .driving)

      try check(route.driving == DrivingDetails(toll: toll, taxi: nil, guides: []), "요금 보존")
    }
  }

  /// 도보와 자동차의 안내 구조가 섞인 응답을 거부한다.
  ///
  /// - Throws: 모드가 다르거나 자동차 정보가 불완전한 경로를 허용하면 실패한다.
  static func checkDrivingContract() async throws {
    /// 백엔드와 공유하는 자동차 응답이다.
    let sample = try self.drivingSample()

    /// 서버가 모드 또는 상세 정보를 잘못 전달한 경우다.
    let invalid = [
      try self.routeSample(),
      sample.replacingOccurrences(of: #""driving":"#, with: #""other":"#),
      sample.replacingOccurrences(of: "315", with: "-1"),
      sample.replacingOccurrences(of: "550", with: "0"),
      sample.replacingOccurrences(of: "127.003", with: "181"),
      sample.replacingOccurrences(of: "[]", with: #"[{"coordinateIndex":0,"text":"직진"}]"#)
    ]

    for json in invalid {
      do {
        _ = try await self.decode(json, mode: .driving)

        throw Failure(description: "자동차 응답 형식 오류 허용")
      } catch ServiceError.decoding {}
    }
  }

  /// 서버에서 받은 자동차 안내 순서와 구간별 거리를 유지한다.
  ///
  /// - Throws: 안내가 변경되거나 도보 안내로 연결되면 실패한다.
  static func checkDrivingGuideOrder() async throws {
    /// 실제 네트워크 서비스로 해석한 예시다.
    let route = try await self.decode(self.drivingSample(), mode: .driving)

    /// 원본 구간 순서에 해당하는 자동차 안내다.
    let guides = [
      DrivingDetails.Guide(distance: 315, guidance: "우회전"),
      DrivingDetails.Guide(distance: 235, guidance: "목적지")
    ]

    try check(route.driving?.displayGuides == guides, "운전 안내 순서")
    try check(route.guidanceByIndex.isEmpty && route.transit == nil, "다른 이동 수단 정보 혼입")
  }

  /// 탐색 실패나 잘못된 도로 정보를 직선 경로로 표시하지 않는다.
  ///
  /// - Throws: 잘못된 결과를 수락하거나 오류 종류가 다르면 실패한다.
  static func checkDrivingFailure() async throws {
    /// 경로 미제공과 응답 해석 오류를 구분한다.
    let cases: [(Int, String, ServiceError)] = [
      (422, "no_route", .noRoute),
      (502, "invalid_route_response", .decoding),
      (502, "route_unavailable", .server(statusCode: 502)),
      (503, "unauthorized", .unauthorized),
      (503, "service_disabled", .serviceDisabled),
      (429, "rate_limited", .rateLimited)
    ]

    for (status, code, expected) in cases {
      do {
        _ = try await self.decode(
          #"{"error":{"code":"\#(code)"}}"#,
          mode: .driving,
          status: status
        )
        throw Failure(description: "잘못된 자동차 경로 수락")
      } catch let error as ServiceError {
        try check(error == expected, "자동차 오류 구분")
      }
    }
  }
}
