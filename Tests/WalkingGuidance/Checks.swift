import Foundation

/// 도보 안내의 상태 전환을 기기와 네트워크 없이 검증한다.
enum Checks {
  /// 탐색 중 내 위치 보기와 안내 중 위치 추적의 복원 상태를 구분한다.
  ///
  /// - Throws: 위치 전환이 이전 지도를 잃거나 다른 모드의 상태를 바꾸면 실패한다.
  static func checkBrowsingLocation() throws {
    /// 위치 전환을 확인하는 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    /// 내 위치를 보기 전의 탐색 화면이다.
    let original = MapCamera(center: self.end, zoomLevel: 15, rotation: 0.5)
    model.updateCamera(original)
    model.focusBrowsingLocation(at: self.start)
    /// 내 위치로 중심만 바꾼 화면이다.
    let focused = MapCamera(center: self.start, zoomLevel: 15, rotation: 0.5)
    try check(model.isLocationFocused && model.userCoordinate == self.start, "내 위치 켜기")
    try check(model.consumePendingCameraTarget() == focused, "확대 단계와 방향 유지")

    model.zoomMap(by: 1, within: 1...21)
    model.prepareForDetailEntry()
    model.beginWalkingRoute(
      origin: self.start,
      destination: PlaceDetailViewModel(place: self.place).destination(at: self.end),
      preview: self.route
    )
    try check(!model.isLocationFocused, "안내에 탐색 토글이 반영됨")
    model.toggleGuidanceLocation()
    model.endWalkingRoute()
    try check(!model.isLocationFocused, "종료 후 탐색 토글 잔존")
    try check(model.consumePendingCameraTarget()?.center == self.start, "현재 위치 초기화")
    model.restoreBrowsingCamera()
    try check(model.consumePendingCameraTarget() == nil, "종료 후 이전 탐색 카메라 잔존")

    model.updateCamera(original)
    model.focusBrowsingLocation(at: self.start)
    model.restoreBrowsingCamera()
    try check(model.consumePendingCameraTarget() == original, "이전 지도 복원")
    model.restoreBrowsingCamera()
    try check(model.consumePendingCameraTarget() == nil, "중복 복원")

    model.focusBrowsingLocation(at: self.start)
    model.moveCamera(to: MapCamera.defaultCenter)
    try check(!model.isLocationFocused, "새 지역 이동 후 이전 토글 유지")
  }

  /// 탐색 지도의 확대 범위와 검색 결과 보존을 확인한다.
  ///
  /// - Throws: 지도 중심이나 검색 상태가 바뀌거나 확대 제한이 동작하지 않으면 실패한다.
  static func checkMapZoom() async throws {
    /// 검색 결과를 고정하고 재검색 여부를 기록하는 서비스다.
    let search = Search()
    search.places = [PlaceDetailViewModel(place: self.place).destination(at: self.end)]
    /// 지도 버튼 입력을 처리할 화면 상태다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    /// 지도 조작 후에도 유지해야 하는 검색 조건이다.
    let request = PlaceSearchRequest.keyword(
      center: self.start,
      keyword: "카페",
      filters: SearchFilters()
    )
    model.submitSearch(request)
    try await self.wait("검색 결과 표시 실패") { model.isResultsSheetVisible }
    model.resultsScrollOffset = 36
    _ = model.consumePendingCameraTarget()

    /// 확대와 축소 전후로 비교할 지도 중심과 회전각이다.
    var expected = MapCamera(center: self.end, zoomLevel: 16, rotation: 0.35)
    model.updateCamera(expected)
    model.zoomMap(by: 1, within: 0...0)
    try check(model.consumePendingCameraTarget() == nil, "지도 준비 전 이동")

    model.zoomMap(by: 1, within: 15...17)
    expected.zoomLevel = 17
    try check(model.consumePendingCameraTarget() == expected, "확대 후 중심 또는 방향 변경")
    model.zoomMap(by: 1, within: 15...17)
    try check(model.consumePendingCameraTarget() == nil, "최대 확대 초과")
    try check(model.isResultsSheetVisible && model.resultsScrollOffset == 36, "목록 상태 변경")

    model.closeSheet()
    model.zoomMap(by: -1, within: 15...17)
    model.zoomMap(by: -1, within: 15...17)
    expected.zoomLevel = 15
    try check(model.consumePendingCameraTarget() == expected, "연속 축소 실패")
    model.zoomMap(by: -1, within: 15...17)
    try check(model.consumePendingCameraTarget() == nil, "최소 확대 미만")
    try check(!model.isResultsSheetVisible && model.camera == expected, "지도 상태 변경")
    try check(model.lastRequest == request && search.count == 1, "검색 조건 변경 또는 재검색")
    try check(model.visiblePlaces == search.places, "검색 결과 변경")
  }

  /// 경로의 직진 거리와 회전 순서가 실제 이동에 따라 줄어드는지 확인한다.
  ///
  /// - Throws: 예상한 동작과 다르면 검사 위치와 원인을 전달한다.
  static func checkTurns() throws {
    /// 북쪽으로 출발하는 좌표다.
    let start = Coordinate(latitude: 37, longitude: 127)
    /// 약 111미터 뒤 오른쪽으로 도는 지점이다.
    let right = Coordinate(latitude: 37.001, longitude: 127)
    /// 동쪽으로 약 89미터 이동한 뒤 왼쪽으로 도는 지점이다.
    let left = Coordinate(latitude: 37.001, longitude: 127.001)
    /// 마지막으로 북쪽으로 진행해 만날 도착점이다.
    let end = Coordinate(latitude: 37.002, longitude: 127.001)
    /// 지도에 표시할 직각 회전 경로다.
    var route = WalkingRoute(
      coordinates: [start, right, left, end],
      distanceMeters: 311,
      expectedTravelTimeSeconds: 230
    )
    /// 이동과 함께 바뀌는 안내 상태다.
    var progress = WalkingRouteProgress(route: route, destination: end)
    try check(progress.upcoming.map(\.direction) == [.right, .left, .destination], "회전 순서")
    try check(progress.upcoming.map(\.meters) == [111, 89, 111], "구간 거리")
    /// 처음과 다음 회전 사이의 거리는 달라지지 않아야 한다.
    let halfway = Coordinate(latitude: 37.0005, longitude: 127)
    progress.update(at: halfway, accuracy: 5, date: Date())
    try check(progress.upcoming.map(\.meters) == [56, 89, 111], "이동 후 거리")
    progress.update(at: right, accuracy: 5, date: Date())
    try check(progress.upcoming.first?.title == "지금 우회전", "즉시 회전")
    /// 오른쪽으로 44미터 걸은 뒤에는 다음 좌회전이 맨 앞이어야 한다.
    let east = Coordinate(latitude: 37.001, longitude: 127.0005)
    progress.update(at: east, accuracy: 5, date: Date())
    try check(progress.upcoming.map(\.direction) == [.left, .destination], "지난 회전 제거")
    try check(progress.upcoming.first?.meters == 44, "다음 회전 거리")
    progress.update(at: end, accuracy: 5, date: Date())
    try check(progress.upcoming.first?.direction == .destination, "도착 안내")
    progress.update(at: end, accuracy: 5, date: Date().addingTimeInterval(3))
    try check(progress.upcoming.isEmpty && progress.hasArrived, "도착 후 안내 제거")

    route.guidanceByIndex = [0: "역 출구까지 직진", 1: "횡단보도에서 좌회전"]
    progress = WalkingRouteProgress(route: route, destination: end)
    try check(progress.upcoming.first?.direction == .left, "제공 방향 우선")
    try check(progress.upcoming.first?.detail == "횡단보도에서 좌회전", "제공 문구 유지")
    try check(progress.upcoming.first?.meters == 111, "제공 구간 거리")
  }

  /// 여덟 방향의 경로가 화면 여백 안에 들어오는지 확인한다.
  ///
  /// - Throws: 예상한 동작과 다르면 검사 위치와 원인을 전달한다.
  static func checkViewport() throws {
    /// 모든 방향에서 공유하는 출발지다.
    let origin = Coordinate(latitude: 37, longitude: 127)
    for dx in -1...1 {
      for dy in -1...1 where dx != 0 || dy != 0 {
        /// 출발지를 기준으로 여덟 방향에 놓인 목적지 중 하나다.
        let end = Coordinate(
          latitude: origin.latitude + Double(dy) * 0.001,
          longitude: origin.longitude + Double(dx) * 0.001
        )
        /// 경로 중간에 양쪽 끝점보다 멀리 돌아가는 지점이다.
        let bend = Coordinate(latitude: 37.002, longitude: 126.998)
        /// 상단 안내와 하단 패널을 제외한 지도 범위다.
        let viewport = WalkingViewport(
          origin: origin,
          destination: end,
          points: [origin, bend, end],
          size: CGSize(width: 390, height: 844),
          top: 230,
          bottom: 290,
          side: 56
        )
        try check(viewport.bounds.count == 2, "지도 경계 두 점 필요")
        /// 남서쪽 경계다.
        let low = viewport.bounds[0]
        /// 북동쪽 경계다.
        let high = viewport.bounds[1]
        for point in [origin, bend, end] {
          /// 왼쪽에서 잰 화면 좌표다.
          let x = 390 * (point.longitude - low.longitude) / (high.longitude - low.longitude)
          /// 위쪽에서 잰 화면 좌표다.
          let y = 844 * (high.latitude - point.latitude) / (high.latitude - low.latitude)
          try check((55.99...334.01).contains(x), "좌우 여백 침범")
          try check((229.99...554.01).contains(y), "상하 여백 침범")
        }
      }
    }
  }

  /// 미리보기부터 도착과 안내 종료까지 검증한다.
  ///
  /// - Throws: 예상한 동작과 다르면 검사 위치와 원인을 전달한다.
  static func checkGuidance() async throws {
    /// 가상의 출발 좌표다.
    let start = Coordinate(latitude: 37, longitude: 127)
    /// 출발지와 목적지 사이의 중간 지점이다.
    let mid = Coordinate(latitude: 37.001, longitude: 127)
    /// 목적지 좌표다.
    let end = Coordinate(latitude: 37.002, longitude: 127)
    /// 안내할 장소다.
    let place = Place(
      id: "A",
      name: "도착",
      category: "",
      coordinate: end,
      distanceMeters: nil,
      details: nil,
      recommendation: nil
    )
    /// 중복 좌표와 긴 직선 구간을 포함하는 경로다.
    let route = WalkingRoute(
      coordinates: [start, start, end],
      distanceMeters: 240,
      expectedTravelTimeSeconds: 180
    )
    /// 센서 역할을 대신하는 서비스다.
    let tracker = Tracker()
    /// 요청을 기록하는 경로 서비스다.
    let routes = Routes()
    /// 검증할 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: Search(),
      walkingRouteService: routes,
      tracker: tracker
    )
    /// 모의 측정의 기준 시각이다.
    let time = Date()

    /// 기기 위치 한 건을 전달한다.
    ///
    /// - Parameters:
    ///   - point: 측정 좌표다.
    ///   - seconds: 기준 시각에서 경과한 시간(초)이다.
    ///   - accuracy: 수평 오차(미터)다.
    func send(_ point: Coordinate, _ seconds: Double, accuracy: Double = 5) {
      /// 측정 시각과 정확도를 포함한 좌표다.
      let fix = WalkingFix(
        coordinate: point,
        accuracy: accuracy,
        date: time.addingTimeInterval(seconds)
      )
      tracker.send?(.success(fix))
    }

    /// 상세 진입 전 카메라다.
    let camera = MapCamera(center: mid, zoomLevel: 15)
    model.resultsScrollOffset = 42
    model.updateCamera(camera)
    model.prepareForDetailEntry()
    model.beginWalkingRoute(origin: start, destination: place, preview: route)
    try check(model.progress?.remainingMeters == 240 && tracker.send == nil, "초기 잔여 거리")
    model.setMapActive(true)
    /// 안내 종료 뒤 도착한 위치를 재현할 함수다.
    guard let late = tracker.send else {
      throw Failure(description: "추적이 시작되지 않았습니다.")
    }
    /// 안내 중에는 탐색 화면과 다른 중심과 방향으로 확대한다.
    let overview = MapCamera(center: end, zoomLevel: 16, rotation: 1.3)
    model.updateCamera(overview)
    model.zoomMap(by: 1, within: 15...17)
    try check(
      model.consumePendingCameraTarget() == MapCamera(
        center: end,
        zoomLevel: 17,
        rotation: 1.3
      ),
      "확대 시 중심과 회전 유지"
    )
    model.zoomMap(by: 1, within: 15...17)
    try check(model.consumePendingCameraTarget() == nil, "최대 확대 제한")
    model.zoomMap(by: -1, within: 15...17)
    try check(model.consumePendingCameraTarget() == overview, "이전 배율 복원")
    model.zoomMap(by: -1, within: 15...17)
    try check(model.consumePendingCameraTarget()?.zoomLevel == 15, "최소 배율")
    model.zoomMap(by: -1, within: 15...17)
    try check(model.consumePendingCameraTarget() == nil && model.camera == camera, "최소 축소 제한")

    /// 내 위치만 보기를 끌 때 복원할 마지막 경로 화면이다.
    let savedCamera = model.routeCamera
    model.toggleGuidanceLocation()
    try check(model.isLocationFocused && model.isFollowing, "위치 추적 시작")
    /// 내 위치 버튼으로 이동한 뒤 지도에서 보고한 카메라다.
    guard let following = model.consumePendingCameraTarget() else {
      throw Failure(description: "위치 이동 실패")
    }
    try check(following.center == start, "출발 좌표")
    model.updateCamera(following)
    model.zoomMap(by: -1, within: 1...21)
    try check(model.consumePendingCameraTarget()?.zoomLevel == 17, "추적 배율")
    send(mid, 1)
    try check(
      model.progress?.remainingMeters == 120 && model.progress?.remainingSeconds == 90,
      "잔여 거리와 시간"
    )
    try check(
      model.consumePendingCameraTarget() == MapCamera(center: mid, zoomLevel: 17, rotation: 1.3),
      "추적 중 지도 방향"
    )
    model.pauseFollowing()
    try check(model.isLocationFocused && !model.isFollowing, "수동 이동 시 추적 중지")
    model.toggleGuidanceLocation()
    try check(
      !model.isLocationFocused && model.consumePendingCameraTarget() == savedCamera,
      "경로 화면 복원"
    )
    try check(model.userCoordinate == mid && model.progress?.remainingMeters == 120, "진행 상태 보존")
    model.toggleGuidanceLocation()
    try check(model.consumePendingCameraTarget()?.center == mid, "현재 위치 복귀")
    model.showRouteOverview()
    try check(!model.isLocationFocused && !model.isFollowing, "전체 경로 보기")
    send(Coordinate(latitude: 37.001, longitude: 127.002), 2)
    try check(
      model.progress?.isOffRoute == true && model.consumePendingCameraTarget() == nil,
      "경로 이탈"
    )
    model.setMapActive(false)
    try check(tracker.send == nil && model.isRouteActive, "탭 이동")
    model.setMapActive(true)
    tracker.send?(.failure(.denied))
    try check(model.trackingMessage != nil, "경고 표시")
    send(end, 3)
    send(end, 4)
    send(end, 5, accuracy: 70)
    send(end, 6)
    try check(model.progress?.hasArrived == false, "부정확한 도착 제외")
    send(end, 8)
    try check(model.progress?.hasArrived == true && tracker.send == nil, "도착 후 추적 중지")
    model.toggleGuidanceLocation()
    model.resultsScrollOffset = 0
    model.endWalkingRoute()
    try check(!model.isLocationFocused, "종료 후 위치 모드 해제")
    late(.success(WalkingFix(coordinate: start, accuracy: 5, date: Date())))
    try check(model.routeCamera == nil, "지연 위치 무시")
    try check(model.userCoordinate == end && model.resultsScrollOffset == 0, "스크롤 초기화")
    /// 도착 후에는 마지막 위치를 중심으로 기본 배율을 적용한다.
    let home = MapCamera(center: end, zoomLevel: MapCamera.defaultZoomLevel)
    try check(model.consumePendingCameraTarget() == home && !model.isRouteActive, "지도 초기화")
    /// 미리보기 경로를 재사용할 때 발생한 조회 횟수다.
    let count = await routes.requests.count
    try check(count == 0, "미리보기 재사용")
  }
}
