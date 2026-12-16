import Foundation

/// 마커에서 길찾기를 시작하고 종료했을 때 지도와 목록이 함께 복원되는지 검사한다.
extension Checks {
  /// 키워드 결과 목록이 열린 상태에서 두 번째 마커로 진입한다.
  ///
  /// - Throws: 검색 조건, 지도 또는 목록의 복원 결과가 다르면 실패한다.
  static func checkKeywordMarker() async throws {
    try await self.checkMarkerReturn(mode: .keyword, open: true)
  }

  /// 두 번째 추천 묶음의 목록을 접은 뒤 마커에서 진입한다.
  ///
  /// - Throws: 이전 추천 묶음과 스크롤이 유지되지 않으면 실패한다.
  static func checkRecommendationMarker() async throws {
    try await self.checkMarkerReturn(mode: .conditions, open: false)
  }

  /// 수동 선택 지역을 유지하며 현재 위치에서 검색한 가까운 곳으로 진입한다.
  ///
  /// - Throws: 검색 기준이나 마커, 접힌 목록 상태가 바뀌면 실패한다.
  static func checkNearbyMarker() async throws {
    try await self.checkMarkerReturn(mode: .nearby, open: false)
  }

  /// 목적지와 다른 좌표의 마커를 함께 제공해 선택 오류와 순서 변경을 구분한다.
  ///
  /// - Parameter count: 반환할 가상 장소의 개수다.
  /// - Returns: 마지막 장소가 도보 경로의 도착점인 목록이다.
  private static func markerPlaces(count: Int) -> [Place] {
    return (0..<count).map { index in
      /// 각 마커마다 다른 좌표를 사용한다.
      let coordinate = Coordinate(
        latitude: self.end.latitude,
        longitude: self.end.longitude + Double(count - index - 1) / 1000
      )
      return Place(
        id: "marker-\(index)",
        name: "장소 \(index)",
        category: "공원",
        coordinate: coordinate,
        distanceMeters: 500 - index * 10,
        details: nil,
        recommendation: nil
      )
    }
  }

  /// 마커 식별자로 장소를 찾고 상세 진입 직전 상태를 기준으로 복귀를 확인한다.
  ///
  /// - Parameters:
  ///   - mode: 지도에 표시할 검색 결과 종류다.
  ///   - open: 마커 선택 직전 목록을 열어 둘지 나타낸다.
  /// - Throws: 지도, 결과 목록 또는 탭 이동 중 경로 상태가 예상과 다르면 실패한다.
  private static func checkMarkerReturn(mode: PlaceSearchMode, open: Bool) async throws {
    /// 검색 결과와 재검색 횟수를 기록할 서비스다.
    let search = Search()
    search.places = self.markerPlaces(count: mode == .conditions ? 12 : 2)
    /// 위치 수신의 중단과 재개를 관찰할 센서다.
    let tracker = Tracker()
    /// 같은 경로를 불필요하게 다시 요청하는지 확인할 서비스다.
    let routes = Routes()
    /// 상세 진입과 길찾기 상태를 관리하는 실제 지도 모델이다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: routes,
      tracker: tracker
    )
    /// 현재 위치와 구분되는 수동 검색 지역이다.
    let region = SearchRegion(id: "R", name: "선택 지역", center: self.responseEnd)
    model.selectRegion(region)
    /// 안내 종료 후에도 유지할 검색 조건이다.
    let filters = SearchFilters(maxDistanceMeters: 800, maxBudgetKRWPerPerson: 15000)
    /// 각 검색 방식에서 기대하는 최초 요청이다.
    let request: PlaceSearchRequest
    switch mode {
    case .keyword:
      request = .keyword(center: region.center, keyword: "공원", filters: filters)
      model.submitSearch(request)
    case .conditions:
      request = .conditions(center: region.center, keyword: "산책", filters: filters)
      model.submitSearch(request)
    case .nearby:
      request = .nearby(center: self.start)
      model.searchNearby(from: self.start)
    }
    try await self.wait("결과 목록이 열리지 않음") { model.isResultsSheetVisible }
    if mode == .conditions { model.showMoreRecommendations() }
    /// 현재 페이지에 나와야 하는 장소와 순서다.
    let expected = Array(search.places.suffix(2))
    model.resultsScrollOffset = 87
    if !open { model.handleBlankMapTap() }
    try check(model.isResultsSheetVisible == open, "상세 진입 전 목록 상태")
    try check(model.isChromeVisible, "목록을 접을 때 검색창까지 숨김")
    try check(model.visiblePlaces == expected, "목록 표시 상태에 따라 마커 변경")
    /// 상세 진입 직전 사용자가 맞춰 둔 지도 중심과 배율, 방향이다.
    let camera = MapCamera(center: region.center, zoomLevel: 14, rotation: 0.35)
    _ = model.consumePendingCameraTarget()
    model.updateCamera(camera)
    /// 실제 마커 선택과 같은 방식으로 화면의 장소 식별자를 조회한다.
    let markerID = expected[1].id
    guard let target = model.visiblePlaces.first(where: { $0.id == markerID }) else {
      throw Failure(description: "선택한 마커의 장소 누락")
    }
    model.prepareForDetailEntry()
    // 상세에서 안내로 전환하는 동안 달라진 상태가 복귀 기준을 덮어쓰면 안 된다.
    model.updateCamera(.default)
    model.resultsScrollOffset = 0
    if open {
      model.closeSheet()
    } else {
      model.selectPlace(id: markerID)
    }
    if mode == .conditions { model.showMoreRecommendations() }
    try check(model.isSheetOpen != open, "목록 상태 변경 실패")
    model.beginWalkingRoute(origin: self.start, destination: target, preview: self.route)
    model.setMapActive(true)
    model.restoreAfterDetail()
    try check(model.detailEntrySnapshot != nil, "안내 중 복귀 정보 소진")
    try check(model.visiblePlaces.isEmpty && !model.isResultsSheetVisible, "안내 중 결과 노출")
    try self.checkTabReturn(model: model, tracker: tracker, destination: target)
    model.endWalkingRoute()

    try check(model.routeState == .idle && model.progress == nil, "종료 후 경로 잔존")
    try check(model.routeCamera == nil && tracker.send == nil, "안내 지도 또는 위치 추적 잔존")
    try check(model.detailEntrySnapshot == nil, "사용한 복귀 정보 잔존")
    try check(model.camera == camera, "상세 진입 전 지도 범위 복원 실패")
    try check(model.consumePendingCameraTarget() == camera, "지도 이동 요청 누락")
    try check(model.consumePendingCameraTarget() == nil, "복귀 지도 이동 요청 중복")
    try check(model.region == region && model.lastRequest == request, "검색 지역 또는 조건 변경")
    try check(model.resultMode == mode && model.visiblePlaces == expected, "마커 좌표나 순서 변경")
    try check(model.isResultsSheetVisible == open, "목록 열림 상태 변경")
    try check(model.isChromeVisible, "안내 종료 후 검색창 누락")
    if !open { model.handleBlankMapTap() }
    try check(model.isResultsSheetVisible && model.places == expected, "이전 목록 재표시 실패")
    try check(model.resultsScrollOffset == 87, "스크롤 복원 실패")
    try check(search.count == 1, "복귀 시 재검색 발생")
    try check(await routes.requests.isEmpty, "탭 이동 중 경로 재조회 발생")
  }

  /// 안내 중 지도를 확대하고 탭을 오가도 경로와 위치 수신 상태가 유지되는지 확인한다.
  ///
  /// - Parameters:
  ///   - model: 경로 안내 중인 지도 상태다.
  ///   - tracker: 지도 탭에서만 위치를 전달할 센서다.
  ///   - destination: 마커로 선택한 목적지다.
  /// - Throws: 경로가 사라지거나 숨긴 탭에서 위치가 바뀌면 실패한다.
  private static func checkTabReturn(
    model: MainMapViewModel,
    tracker: Tracker,
    destination: Place
  ) throws {
    /// 위치 추적이 시작된 경로의 상태다.
    let loaded = WalkingRouteState.loaded(
      origin: self.start,
      destination: destination,
      route: self.route
    )
    /// 안내 중 탐색 지도와 다른 중심으로 이동한 상태다.
    let mid = Coordinate(latitude: 37.001, longitude: 127)
    model.updateCamera(MapCamera(center: mid, zoomLevel: 16, rotation: 0.7))
    model.zoomRoute(by: 1, within: 1...21)
    /// 다른 탭으로 이동하기 전 안내 지도 상태다.
    let zoomed = MapCamera(center: mid, zoomLevel: 17, rotation: 0.7)
    try check(model.consumePendingCameraTarget() == zoomed, "안내 지도 확대 실패")
    guard let receive = tracker.send else { throw Failure(description: "위치 수신 시작 실패") }
    /// 탭 복귀 후 진행률이 갱신되는지 비교할 중간 위치다.
    let fix = WalkingFix(coordinate: mid, accuracy: 5, date: Date())
    model.setMapActive(false)
    receive(.success(fix))
    try check(tracker.send == nil && model.userCoordinate == self.start, "비활성 탭에서 위치 반영")
    try check(model.routeState == loaded && model.routeCamera == zoomed, "탭 이동 중 경로 변경")
    model.setMapActive(true)
    try check(model.routeState == loaded && model.routeCamera == zoomed, "탭 복귀 후 경로 변경")
    tracker.send?(.success(fix))
    try check(model.userCoordinate == mid && model.progress?.remainingMeters == 120, "추적 재개 실패")
  }
}
