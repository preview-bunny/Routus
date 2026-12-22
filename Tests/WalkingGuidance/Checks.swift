import Foundation

/// 도보 안내의 상태 전환을 기기와 네트워크 없이 검증한다.
enum Checks {
  /// 초기 위치, 선택 지역, 지도 이동, 내 위치 복귀에 따라 세 검색의 좌표를 확인한다.
  ///
  /// - Throws: 검색 모드 사이에서 기준이 다르거나 복귀 시 이전 결과가 남으면 실패한다.
  static func checkBrowsingLocation() async throws {
    /// 실제 검색 서비스 대신 들어온 요청을 보관하는 서비스다.
    let search = Search()

    /// 공통 검색 기준을 사용하는 메인 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )

    /// 실제 위치와 다른 곳을 탐색하는 시나리오의 선택 지역이다.
    let region = SearchRegion(id: "gangnam", name: "강남역", center: self.end)
    model.updateUserCoordinate(self.start)

    try await self.checkSearchCenters(model, using: search, expected: self.start)

    model.selectRegion(region)
    /// 사용자가 지역 선택 이후 지도만 옮겼을 때의 카메라 상태다.
    let movedCamera = MapCamera(center: self.responseEnd, zoomLevel: 15, rotation: 0.5)
    model.updateCamera(movedCamera)
    try check(model.camera == movedCamera && model.searchCenter == region.center, "지도 이동과 기준 분리")

    try await self.checkSearchCenters(model, using: search, expected: region.center)

    model.updateCamera(movedCamera)
    model.returnToUserLocation(at: self.start)
    try check(model.region == nil && model.lastRequest == nil, "선택 지역과 이전 결과 초기화")
    /// 내 위치로 복귀할 때 기존 확대 단계와 방향을 유지한 카메라다.
    let returnedCamera = MapCamera(center: self.start, zoomLevel: 15, rotation: 0.5)
    try check(model.consumePendingCameraTarget() == returnedCamera, "내 위치로 지도 복귀")

    try await self.checkSearchCenters(model, using: search, expected: self.start)
  }

  /// 위치가 없을 때 검색을 보류하고 직접 선택한 지역에서 검색을 재개하는지 확인한다.
  ///
  /// - Throws: 기본 지도 좌표로 요청하거나 위치 확인 실패로 선택 지역을 잃으면 실패한다.
  static func checkSearchWithoutLocation() async throws {
    /// 위치를 받지 못한 동안 요청이 만들어지는지 기록한다.
    let search = Search()

    /// 현재 위치를 받지 못한 최초 앱 상태다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )

    for makeRequest in self.searchRequests {
      model.submitSearchAtCenter(makeRequest)
    }
    try check(model.camera == .default, "기본 지도 유지")
    try check(model.searchCenter == nil && model.lastRequest == nil, "위치 없이 검색 전송")
    try check(search.requests.isEmpty, "기본 지도 좌표가 서버에 전달됨")

    /// 위치가 없어도 사용자가 직접 탐색할 수 있는 지역이다.
    let region = SearchRegion(id: "gangnam", name: "강남역", center: self.end)
    model.selectRegion(region)

    try await self.checkSearchCenters(model, using: search, expected: region.center)

    /// 위치 재조회 실패 직전의 지도 상태다.
    let camera = model.camera
    /// 위치 재조회 실패 직전의 마지막 검색 요청이다.
    let lastRequest = model.lastRequest
    model.returnToUserLocation(at: nil)
    try check(model.region == region && model.camera == camera, "실패 후 선택한 지역과 지도 유지")
    try check(model.lastRequest == lastRequest, "실패 후 기존 검색 유지")

    try await self.checkSearchCenters(model, using: search, expected: region.center)

    model.returnToUserLocation(at: self.start)

    try await self.checkSearchCenters(model, using: search, expected: self.start)
  }

  /// 세 검색 모드의 요청을 기준 좌표로 만든다.
  private static var searchRequests: [(Coordinate) -> PlaceSearchRequest] {
    [
      { .keyword(center: $0, keyword: "카페", filters: .init(maxDistanceMeters: 500)) },
      { .conditions(center: $0, keyword: nil, filters: .init(maxDistanceMeters: 500)) },
      { .nearby(center: $0) },
    ]
  }

  /// 세 검색 모드가 공통 기준 좌표를 사용해 서비스까지 전달되는지 확인한다.
  ///
  /// - Parameters:
  ///   - model: 검색 기준을 결정하는 지도 상태다.
  ///   - search: 실제 전달된 요청을 기록하는 검색 서비스다.
  ///   - expected: 세 검색 요청에 공통으로 들어갈 기준점이다.
  /// - Throws: 요청이 누락되거나 다른 기준점이 전달되면 실패한다.
  private static func checkSearchCenters(
    _ model: MainMapViewModel,
    using search: Search,
    expected: Coordinate
  ) async throws {
    for makeRequest in self.searchRequests {
      /// 서비스를 호출하기 전까지 전달된 요청 수다.
      let requestCount = search.requests.count
      model.submitSearchAtCenter(makeRequest)
      try await self.wait("검색 요청 전달 지연") { search.requests.count == requestCount + 1 }
      try check(search.requests.last == makeRequest(expected), "검색 기준 좌표 불일치")
    }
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

  /// 가까운 곳 버튼과 목록·마커 선택의 확대 및 상세 복귀를 검사한다.
  ///
  /// - Throws: 지도 확대, 검색 기준 또는 시트 상태가 달라지면 실패한다.
  static func checkNearbyZoom() async throws {
    /// 검색 중심과 다른 위치의 장소다.
    let place = PlaceDetailViewModel(place: self.place).destination(at: self.end)
    /// 고정된 장소를 반환할 검색 서비스다.
    let search = Search()
    search.places = [place]

    /// 목록 선택과 지도 마커 선택을 같은 지도에서 재현한다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )

    model.updateUserCoordinate(self.start)
    model.updateCamera(MapCamera(center: self.end, zoomLevel: 16, rotation: 0.35))
    model.submitSearchAtCenter { .nearby(center: $0) }
    /// 검색 버튼으로 확대할 때 지도 방향을 유지한다.
    let nearby = MapCamera(center: self.start, zoomLevel: 18, rotation: 0.35)
    try check(model.consumePendingCameraTarget() == nearby, "가까운 곳 검색 기준 확대 실패")
    try await self.wait("주변 결과 누락") { model.isResultsSheetVisible }

    for fromList in [false, true] {
      model.updateCamera(nearby)
      if fromList {
        model.selectPlace(id: place.id)
      } else {
        model.closeSheet()
      }
      model.highlightForDetail(place)
      /// 장소를 선택한 뒤 상세에서 돌아와도 유지할 지도 범위다.
      let target = MapCamera(center: self.end, zoomLevel: 19, rotation: 0.35)
      try check(model.consumePendingCameraTarget() == target, "주변 장소 확대 실패")
      model.prepareForDetailEntry()
      model.updateCamera(.default)
      model.restoreAfterDetail()
      try check(model.camera == target && model.isSheetOpen == fromList, "상세 복귀 상태 변경")
      try check(model.searchCenter == self.start && search.count == 1, "주변 검색 기준 변경")
    }

    model.submitSearchAtCenter { .nearby(center: $0) }
    try check(model.camera.zoomLevel == 19, "가까운 곳 재검색 시 축소")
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

  /// 미리보기와 반복 위치 이동부터 도착과 안내 종료까지 검증한다.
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
    /// 출발 핀과 구분해 표시할 최신 기기 위치다.
    let nearby = Coordinate(latitude: start.latitude + 0.00002, longitude: start.longitude)
    model.beginWalkingRoute(
      origin: start,
      destination: place,
      preview: route,
      currentLocation: nearby,
      previewCamera: camera
    )
    try check(model.userCoordinate == nearby && model.routeCamera == camera, "미리보기 지도 유지")
    try check(model.routeState.mapPath?.origin == start, "출발 핀 유지")
    try check(model.progress?.remainingMeters == 240 && tracker.send == nil, "초기 잔여 거리")
    model.setMapActive(true)
    /// 안내 종료 뒤 도착한 위치를 재현할 함수다.
    guard
      let late = tracker.send
    else {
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

    /// 위치 버튼은 현재 확대 단계와 방향을 유지하고 중심만 바꾼다.
    let centered = MapCamera(center: nearby, zoomLevel: 15, rotation: 1.3)
    for _ in 0..<2 {
      model.centerOnGuidanceLocation()
      try check(model.consumePendingCameraTarget() == centered, "연속 탭 시 현재 위치 유지")
    }
    model.updateCamera(centered)
    send(mid, 1)
    try check(
      model.progress?.remainingMeters == 120 && model.progress?.remainingSeconds == 90,
      "잔여 거리와 시간"
    )
    try check(model.consumePendingCameraTarget() == nil, "위치 갱신 시 자동 이동 방지")
    model.updateCamera(overview)
    model.centerOnGuidanceLocation()
    try check(
      model.consumePendingCameraTarget() == MapCamera(center: mid, zoomLevel: 16, rotation: 1.3),
      "지도 조작 후 최신 위치로 이동"
    )
    try check(model.userCoordinate == mid && model.progress?.remainingMeters == 120, "진행 상태 보존")
    model.showRouteOverview()
    try check(model.consumePendingCameraTarget() == nil, "전체 경로 보기")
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
    model.centerOnGuidanceLocation()
    try check(model.consumePendingCameraTarget()?.center == end, "도착 후 위치 확인")
    model.resultsScrollOffset = 0
    model.endWalkingRoute()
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
