import Foundation

/// 위치 정확도와 경로의 경계값 및 수신 중단 후 복귀를 검증한다.
extension Checks {
  /// 성수역 부근에서 위도 차이를 미터 단위로 지정한다.
  ///
  /// - Parameter meters: 기준점에서 북쪽으로 이동한 거리(미터)다.
  /// - Returns: 경계값 검사에 사용할 좌표다.
  private static func north(_ meters: Double) -> Coordinate {
    Coordinate(latitude: 37.5445 + meters / 111_320, longitude: 127.056)
  }

  /// 도착점에서 남쪽으로 이어지는 직선 경로를 만든다.
  ///
  /// - Parameter distance: 제공자가 보고한 도보 거리(미터)다.
  /// - Returns: 길이 100미터인 경로의 초기 진행 상태다.
  private static func straightPath(distance: Int = 100) -> WalkingRouteProgress {
    /// 실제 좌표 길이와 제공 거리의 비율을 바꿀 수 있는 경로다.
    let route = WalkingRoute(
      coordinates: [self.north(-100), self.north(0)],
      distanceMeters: distance,
      expectedTravelTimeSeconds: 80
    )

    return WalkingRouteProgress(route: route, destination: self.north(0))
  }

  /// 위치 갱신과 도착 판정에 쓰이는 서로 다른 정확도 기준을 확인한다.
  ///
  /// - Throws: 오차에 따른 진행률과 도착 여부가 다르면 실패한다.
  static func checkFixAccuracy() throws {
    for accuracy in [5.0, 10, 10.1, 19, 20, 21, 30, 31, 50, 100] {
      /// 각 오차를 독립적으로 검사할 진행 상태다.
      var progress = self.straightPath()
      for seconds in [0.0, 2] {
        progress.update(
          at: self.north(-10),
          accuracy: accuracy,
          date: Date(timeIntervalSince1970: seconds)
        )
      }
      try check(progress.hasArrived == (accuracy <= 10), "오차 \(accuracy)m 도착")
      try check((progress.remainingMeters < 100) == (accuracy <= 30), "오차 \(accuracy)m 진행")
    }
  }

  /// 경로 끝에서 이탈 기준을 넘었다가 복귀할 때 진행률이 회복되는지 확인한다.
  ///
  /// - Throws: 이탈 기준이나 남은 거리와 시간이 다르면 실패한다.
  static func checkDeviationLimit() throws {
    for meters in [49.0, 50, 51] {
      /// 이탈 전에는 경로의 절반을 걸었다.
      var progress = self.straightPath()
      progress.update(at: self.north(-50), accuracy: 5, date: .distantPast)
      progress.update(at: self.north(meters), accuracy: 5, date: Date())
      try check(progress.isOffRoute == (meters > 50), "경로에서 \(meters)m 이탈 판정")
      if meters > 50 {
        try check(progress.remainingMeters == 50 && progress.remainingSeconds == 40, "이탈 중 변경")
      }
      progress.update(at: self.north(-25), accuracy: 5, date: Date())
      try check(!progress.isOffRoute && progress.remainingMeters == 25, "경로 복귀")
    }
  }

  /// 직선거리와 남은 도보 거리, 측정 시간의 상한과 하한을 따로 검증한다.
  ///
  /// - Throws: 조건 하나라도 충족하지 못한 위치에서 도착하거나 경계값을 놓치면 실패한다.
  static func checkArrivalLimits() throws {
    /// 직선거리(미터), 전체 도보 거리(미터), 경과 시간(초), 도착 여부다.
    let cases: [(Double, Int, Double, Bool)] = [
      (9, 100, 1, false), (9, 100, 2, true), (9, 100, 15, true), (9, 100, 16, false),
      (10, 100, 2, true), (10.1, 100, 2, false), (10, 400, 2, true), (10, 410, 2, false)
    ]

    for (meters, distance, elapsed, expected) in cases {
      /// 직선거리와 도보 거리를 별도로 반영하는 진행 상태다.
      var progress = self.straightPath(distance: distance)
      for seconds in [0, elapsed] {
        progress.update(
          at: self.north(-meters),
          accuracy: 5,
          date: Date(timeIntervalSince1970: seconds)
        )
      }
      try check(progress.hasArrived == expected, "도착 \(meters)m / \(distance)m / \(elapsed)초")
    }
  }

  /// 순간적인 좌표 이동과 위치 수신 실패가 도착으로 이어지지 않는지 확인한다.
  ///
  /// - Throws: 추적이 잘못 종료되거나 복구 후에도 오류가 남으면 실패한다.
  static func checkTrackingRecovery() throws {
    /// 위치 수신과 중단을 관찰하는 모의 센서다.
    let tracker = Tracker()

    /// 실제 안내와 같은 위치 콜백을 받는 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: Routes(),
      tracker: tracker
    )

    model.setMapActive(true)
    model.beginWalkingRoute(
      origin: self.start,
      destination: PlaceDetailViewModel(place: self.place).destination(at: self.end),
      preview: self.route
    )

    /// 안내 시작 후 지정한 시각에 위치 한 건을 전달한다.
    ///
    /// - Parameters:
    ///   - point: 센서가 측정한 좌표다.
    ///   - seconds: 시작 후 경과한 시간(초)이다.
    func send(_ point: Coordinate, at seconds: Double) {
      /// 정확한 좌표가 일시적으로 튀는 상황도 재현한다.
      let fix = WalkingFix(
        coordinate: point,
        accuracy: 5,
        date: Date(timeIntervalSince1970: seconds)
      )

      tracker.send?(.success(fix))
    }

    tracker.sendHeading?(.pi / 2)
    try check(model.guidanceHeading == .pi / 2, "안내 중 기기 방향 누락")
    tracker.sendHeading?(nil)
    try check(model.guidanceHeading == nil, "방향 수신 실패 후 화살표 잔존")
    tracker.sendHeading?(.pi)

    send(self.end, at: 0)
    send(self.start, at: 1)
    try check(model.progress?.remainingMeters == 240, "일시적 위치 이동 후 복구")
    send(self.end, at: 2)
    try check(model.progress?.hasArrived == false, "단일 측정으로 도착")
    tracker.send?(.failure(.unavailable))
    try check(model.trackingMessage != nil && tracker.send != nil, "수신 실패 안내")
    send(self.end, at: 5)
    try check(model.trackingMessage == nil, "위치 복구 후 오류 유지")
    try check(model.progress?.hasArrived == false, "수신 실패 전후 위치로 도착")
    tracker.sendHeading?(.pi)
    model.setMapActive(false)
    try check(model.guidanceHeading == nil, "앱 비활성화 후 방향 잔존")
    model.setMapActive(true)
    send(self.end, at: 8)
    try check(model.progress?.hasArrived == false, "추적 중단 전후 위치로 도착")
    tracker.sendHeading?(.pi)
    send(self.end, at: 10)
    try check(model.guidanceHeading == nil, "도착 후 방향 잔존")
    try check(model.progress?.hasArrived == true && tracker.send == nil, "도착 후 수신 종료")
  }
}
