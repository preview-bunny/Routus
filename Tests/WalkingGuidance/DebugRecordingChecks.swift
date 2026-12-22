import Foundation

/// 실제 위치 서비스나 앱 캐시를 사용하지 않고 현장 기록을 검증한다.
extension Checks {
  /// 기록 시작 전과 종료 후에는 쓰지 않고 공유할 CSV에는 좌표를 남기지 않는다.
  ///
  /// - Throws: 파일의 수명, 열 구성, 상태 전환이나 위치 정보 제외가 잘못되면 실패한다.
  static func checkDebugRecording() throws {
    /// 각 실행에서만 사용할 임시 기록 경로다.
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      // 임시 파일 정리 실패가 검사 결과를 덮어쓰지 않게 한다.
      try? FileManager.default.removeItem(at: url)
    }
    /// 실시간 표시와 파일 저장을 함께 검증할 기록기다.
    let log = WalkingDebugRecorder(url: url)

    /// 경로와 약 90미터 떨어진 모의 측정값이다.
    var fix = WalkingFix(
      coordinate: Coordinate(latitude: 37.001234, longitude: 127.001015),
      accuracy: 5,
      date: Date(),
      speed: 1.25
    )

    /// 실제 앱과 같은 계산을 거친 이탈 상태다.
    var progress = WalkingRouteProgress(route: self.route, destination: self.end)
    progress.update(at: fix.coordinate, accuracy: fix.accuracy, date: fix.date)
    log.receive(.success(fix), progress: progress)
    try check(log.summary.contains("이탈") && !log.hasLog, "기록 전 표시와 저장")
    try check(!FileManager.default.fileExists(atPath: url.path), "자동 기록 생성")
    try check(log.brief.hasPrefix("이탈 · "), "접은 패널 상태 표시")
    try check(log.summary.hasPrefix("이탈 · 진행 "), "펼친 패널 첫 줄 상태")

    log.start()
    log.receive(.success(fix), progress: progress)
    log.deleteLog()
    try check(log.isRecording && log.hasLog, "기록 도중 삭제")
    fix = WalkingFix(coordinate: self.end, accuracy: 31, date: Date())
    log.receive(.success(fix), progress: progress)
    try check(log.summary.contains("부정확"), "오차 경고 누락")
    try check(log.brief.hasPrefix("부정확"), "부정확 상태 표시")
    log.receive(.failure(.unavailable), progress: progress)
    log.pause()
    log.stop()
    log.receive(.success(fix), progress: progress)
    try check(!log.isRecording && log.count == 4, "중단 후 추가 기록")

    /// 파일 공유 직전 각 행의 열과 개인정보 제외 여부를 확인한다.
    let csv = try String(contentsOf: url, encoding: .utf8)
    /// 상태 변화가 누락되지 않았는지 확인할 행 목록이다.
    let rows = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
    try check(rows.count == 7 && rows.last?.contains("종료") == true, "종료 행 누락")
    try check(rows.allSatisfy { $0.components(separatedBy: ",").count == 11 }, "CSV 열 불일치")
    try check(rows[2].contains("이탈") && rows[2].contains(",5.0,1."), "속도와 경로 표시")
    try check(rows[3].contains("위치 부정확,31.0,,,,,,,,"), "무효 위치에 이전 거리 기록")
    try check(!csv.contains("37.001234") && !csv.contains("127.001015"), "좌표 저장")

    /// 재실행한 앱에서 기존 기록을 열고 덮어쓰지 않는지 확인한다.
    let restored = WalkingDebugRecorder(url: url)
    restored.start()
    try check(restored.hasLog && !restored.isRecording, "기존 기록 덮어쓰기")
    restored.deleteLog()
    try check(!FileManager.default.fileExists(atPath: url.path), "파일 삭제 실패")
  }

  /// 실제 지도 상태가 측정마다 한 번만 기록하고 도착과 안내 종료에서 파일을 닫는다.
  ///
  /// - Throws: 일시 정지나 도착 판정, 자동 종료 처리가 누락되면 실패한다.
  static func checkDebugStop() throws {
    /// 실행 중에만 쓰는 기록 파일이다.
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      // 임시 파일 정리 실패가 검사 결과를 덮어쓰지 않게 한다.
      try? FileManager.default.removeItem(at: url)
    }
    /// 실제 위치 대신 지정된 시각에 위치를 전달한다.
    let tracker = Tracker()

    /// 지도 안내와 기록기의 연동을 확인할 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: Routes(),
      tracker: tracker
    )

    /// 앱 캐시 대신 임시 경로를 쓰는 기록기다.
    let log = WalkingDebugRecorder(url: url)
    model.walkingDebug = log
    model.setMapActive(true)
    model.beginWalkingRoute(
      origin: self.start,
      destination: PlaceDetailViewModel(place: self.place).destination(at: self.end),
      preview: self.route
    )
    log.start()
    model.setMapActive(false)
    model.setMapActive(true)
    /// 서로 다른 시점에 도착 조건을 확인한다.
    let time = Date()
    for seconds in [0.0, 3] {
      /// 목적지에 정지한 상태의 측정값이다.
      let fix = WalkingFix(
        coordinate: self.end,
        accuracy: 5,
        date: time.addingTimeInterval(seconds),
        speed: 0
      )

      tracker.send?(.success(fix))
      if seconds == 0 {
        try check(log.summary.contains("확인 중"), "도착 후보 누락")
      }
    }
    try check(!log.isRecording && log.count == 3, "도착 시 기록 종료")
    /// 실제 판정 결과와 종료 순서를 기록한 파일이다.
    let csv = try String(contentsOf: url, encoding: .utf8)
    try check(csv.contains("일시 정지") && csv.contains(",정상,도착,"), "일시 정지와 도착 기록")
    log.deleteLog()
    model.beginWalkingRoute(
      origin: self.start,
      destination: PlaceDetailViewModel(place: self.place).destination(at: self.end),
      preview: self.route
    )
    log.start()
    model.endWalkingRoute()
    try check(log.hasLog && !log.isRecording, "안내 종료 후 파일 공유 불가")
  }
}

/// 시뮬레이터 제어가 실제 안내 판정을 거치는지 확인한다.
extension Checks {
  /// 위치 입력 분리, 자동 이동, 정지와 이탈 복귀, 도착과 초기화를 검증한다.
  ///
  /// - Throws: 모의 위치가 안내 상태와 다르거나 중단 후에도 갱신되면 실패한다.
  static func checkSimulationControls() async throws {
    /// 모의 이동 중 실제 센서 연결이 해제되는지 확인한다.
    let tracker = Tracker()

    /// 현재 안내와 동일한 경로를 재생하는 지도 상태다.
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
    /// 늦게 도착한 실제 측정값을 재현할 수신 함수다.
    let late = tracker.send
    model.controlSimulation(.play)
    let summary = model.walkingDebug.summary
    try check(summary.contains("속도 5.0m/s"), "모의 이동 속도 표시")
    try check(summary.contains("≤10m 오차 · 직선 ≤10m"), "도착 기준 표시")
    late?(.success(WalkingFix(coordinate: self.end, accuracy: 5, date: Date())))
    try check(tracker.send == nil && model.userCoordinate == self.start, "위치 입력 분리")

    try await Task.sleep(for: .milliseconds(1300))

    model.controlSimulation(.play)
    /// 정지와 복귀 후에도 유지해야 할 도로 위 위치다.
    let paused = model.userCoordinate
    try check(paused != self.start && model.simulation?.isPlaying == false, "자동 이동과 정지")
    model.controlSimulation(.deviation)
    try check(model.progress?.isOffRoute == true, "이탈 판정")
    model.controlSimulation(.deviation)
    try check(model.userCoordinate == paused && model.progress?.isOffRoute == false, "원위치 복귀")
    model.controlSimulation(.arrival)
    try check(model.progress?.isConfirmingArrival == true, "즉시 도착 처리 방지")

    try await Task.sleep(for: .milliseconds(2500))

    try check(model.progress?.hasArrived == true && model.simulation?.isPlaying == false, "도착")
    model.controlSimulation(.reset)
    try check(model.progress?.completedPercent == 0 && tracker.send != nil, "GPS 복구")
    model.controlSimulation(.play)
    model.setMapActive(false)
    model.setMapActive(true)
    try check(model.simulation?.isPlaying == false && tracker.send == nil, "앱 복귀 시 정지")
    model.controlSimulation(.arrival)
    model.endWalkingRoute()
    try check(model.simulation == nil && model.userCoordinate == self.start, "가상 위치 해제")
  }
}
