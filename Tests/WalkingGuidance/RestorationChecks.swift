import Foundation

/// 마커에서 길찾기를 시작하고 종료했을 때 지도와 목록이 함께 복원되는지 검사한다.
extension Checks {
  /// 장소만 반환한 조건 검색, 정상 추천, 빈 결과를 차례로 반영하는지 검사한다.
  ///
  /// - Throws: 안내와 목록, 지도 마커 또는 추천 묶음 상태가 예상과 다르면 실패한다.
  static func checkRecommendationFallback() async throws {
    /// 조건 검색에 전달할 응답을 제어하는 모의 서비스다.
    let search = Search()
    search.places = self.markerPlaces(count: 12)
    search.recommendationUnavailable = true
    /// 검색 결과와 상세 복귀 상태를 확인할 지도 모델이다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    /// 세 가지 서버 응답을 동일한 검색 조건에서 비교하기 위한 요청이다.
    let request = PlaceSearchRequest.conditions(center: self.start, keyword: nil, filters: .init())

    model.submitSearch(request)
    try await self.wait("장소 결과 목록이 열리지 않음") { model.isResultsSheetVisible }
    try check(model.isShowingRecommendationFallback, "추천을 생성하지 못했다는 안내 누락")
    try check(model.resultsTitle == "조건에 맞는 장소", "장소 결과 제목")
    try check(model.places == search.places && model.visiblePlaces == search.places, "전체 장소 표시")
    try check(!model.showsRecommendationPages, "장소 목록에 추천 묶음 표시")
    model.prepareForDetailEntry()
    model.restoreAfterDetail()
    try check(model.isShowingRecommendationFallback, "상세 복귀 시 안내 누락")

    search.recommendationUnavailable = false
    search.places = search.places.map { place in
      Place(
        id: place.id,
        name: place.name,
        category: place.category,
        coordinate: place.coordinate,
        distanceMeters: place.distanceMeters,
        details: place.details,
        recommendation: Recommendation(
          activityName: "둘러보기",
          reason: "가까운 장소입니다.",
          estimatedDurationSeconds: nil,
          estimatedCostKRWPerPerson: nil
        )
      )
    }
    model.submitSearch(request)
    try await self.wait("정상 추천 결과 목록이 열리지 않음") { model.isResultsSheetVisible }
    try check(!model.isShowingRecommendationFallback, "정상 추천에 예외 안내가 남음")
    try check(model.showsRecommendationPages && model.canShowMoreRecommendations, "추천 묶음 누락")
    try check(model.places.allSatisfy { $0.recommendation != nil }, "추천 활동 누락")

    search.places = []
    model.submitSearch(request)
    try await self.wait("빈 결과 안내가 표시되지 않음") {
      model.statusBanner == .empty(mode: .conditions)
    }
    try check(!model.isResultsSheetVisible && model.visiblePlaces.isEmpty, "빈 결과에 장소가 남음")
    try check(!model.isShowingRecommendationFallback, "빈 결과에 추천 실패 안내가 표시됨")
  }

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

    /// 종료 전에 등록된 위치 수신 함수로 늦은 좌표 전달을 재현한다.
    guard let receive = tracker.send else {
      throw Failure(description: "탭 복귀 후 위치 수신 누락")
    }

    /// 안내 중 마지막으로 확인한 위치다.
    let lastLocation = model.userCoordinate
    model.toggleGuidanceLocation()
    try check(model.isFollowing && model.isLocationFocused, "내 위치 보기 진입 실패")
    model.endWalkingRoute()
    try check(!model.isFollowing && !model.isLocationFocused, "종료 후 위치 자동 이동 잔존")
    receive(.success(WalkingFix(coordinate: self.end, accuracy: 5, date: Date())))
    try check(model.userCoordinate == lastLocation, "종료된 안내에서 위치 갱신")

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

    guard let receive = tracker.send else {
      throw Failure(description: "위치 수신 시작 실패")
    }

    /// 탭 복귀 후 진행률이 갱신되는지 비교할 중간 위치다.
    let fix = WalkingFix(coordinate: mid, accuracy: 5, date: Date())
    model.setMapActive(false)
    receive(.success(fix))
    try check(tracker.send == nil && model.userCoordinate == self.start, "비활성 탭에서 위치 반영")
    try check(model.routeState == loaded && model.routeCamera == zoomed, "탭 이동 중 경로 변경")

    model.setMapActive(true)
    try check(model.routeState == loaded && model.routeCamera == zoomed, "탭 복귀 후 경로 변경")
    tracker.send?(.success(fix))
    try check(
      model.userCoordinate == mid && model.progress?.remainingMeters == 120,
      "추적 재개 실패"
    )
  }
}

/// 검색 결과에서 경로 조회를 중단한 직후와 지연 응답 처리 후의 탐색 상태를 검사한다.
extension Checks {
  /// 목록에서 경로를 조회하다 종료한 뒤 성공 응답이 도착하는 경우를 확인한다.
  ///
  /// - Throws: 선택한 장소나 열린 목록이 달라지거나 안내가 다시 시작되면 실패한다.
  static func checkLoadingReturn() async throws {
    try await self.checkInterruptedReturn(retrying: false)
  }

  /// 접힌 목록에서 경로 재시도 중 종료한 뒤 실패 응답이 도착하는 경우를 확인한다.
  ///
  /// - Throws: 오류 안내가 다시 나타나거나 결과와 지도 범위가 달라지면 실패한다.
  static func checkRetryReturn() async throws {
    try await self.checkInterruptedReturn(retrying: true)
  }

  /// 상세 진입 시점의 선택과 지도 상태가 경로 조회 결과보다 우선하는지 확인한다.
  ///
  /// - Parameter retrying: 첫 조회 실패 후 재시도하는 시나리오인지 나타낸다.
  /// - Throws: 조회 순서나 종료 직후 및 지연 응답 이후의 복원 상태가 다르면 실패한다.
  private static func checkInterruptedReturn(retrying: Bool) async throws {
    /// 정렬 순서가 바뀌었는지 비교할 검색 결과다.
    let places = self.markerPlaces(count: 5)
    /// 새로 검색하지 않고 기존 목록을 사용하는지 확인할 검색 서비스다.
    let search = Search()
    search.places = places
    /// 성공과 실패 응답 시점을 지정할 경로 서비스다.
    let routes = Routes()
    /// 종료 후 위치 수신이 다시 시작되는지 확인할 센서다.
    let tracker = Tracker()
    /// 목록과 마커를 공유하는 지도 상태다.
    let model = MainMapViewModel(
      placeSearchService: search,
      walkingRouteService: routes,
      tracker: tracker
    )
    model.setMapActive(true)

    /// 검색 지역은 경로의 출발지와 구분한다.
    let region = SearchRegion(id: "manual", name: "선택 지역", center: self.responseEnd)
    model.selectRegion(region)
    /// 취소 후에도 유지할 검색어와 조건이다.
    let request = PlaceSearchRequest.keyword(
      center: region.center,
      keyword: "공원",
      filters: SearchFilters(maxDistanceMeters: 800, maxBudgetKRWPerPerson: 15000)
    )
    model.submitSearch(request)
    try await self.wait("검색 결과 준비 실패") { model.isResultsSheetVisible }

    /// 길찾기 목적지와 구분되는 기존 선택 마커다.
    let selected = places[1].id
    model.selectPlace(id: selected)
    if retrying { model.closeSheet() }

    /// 상세를 열기 직전 탐색하던 위치와 확대 단계, 회전각이다.
    let camera = MapCamera(center: places[2].coordinate, zoomLevel: 15, rotation: 0.25)
    _ = model.consumePendingCameraTarget()
    model.updateCamera(camera)
    model.resultsScrollOffset = 96.5

    model.prepareForDetailEntry()
    model.updateCamera(.default)
    model.resultsScrollOffset = 0
    if retrying {
      model.selectPlace(id: places[0].id)
    } else {
      model.closeSheet()
    }

    /// 도보 경로를 조회할 마지막 장소다.
    let target = places[4]
    if retrying {
      await routes.respond(0, with: .failure(.noRoute))
      model.beginWalkingRoute(origin: self.start, destination: target)
      try await self.wait("첫 조회 실패 누락") { model.routeFailureMessage != nil }
    }

    /// 종료할 요청이 응답까지 처리한 시점을 구분한다.
    weak var pending: RequestToken?
    self.token.withValue(RequestToken()) {
      pending = self.token.get()
      if retrying {
        model.retryWalkingRoute()
      } else {
        model.beginWalkingRoute(origin: self.start, destination: target)
      }
    }

    /// 응답을 보류한 요청의 순번이다.
    let index = retrying ? 1 : 0
    try await self.wait("조회 시작 누락") { await routes.requests.count == index + 1 }
    try check(pending != nil && model.isRouteActive, "응답 전 요청 종료")
    try check(model.visiblePlaces.isEmpty && !model.isResultsSheetVisible, "조회 중 결과 노출")
    try check(!model.isChromeVisible && model.selectedPlaceID == nil, "조회 중 탐색 상태 노출")
    model.updateCamera(MapCamera(center: self.start, zoomLevel: 18, rotation: 0.7))
    model.handleBlankMapTap()
    model.endWalkingRoute()

    /// 종료 직후와 늦은 응답이 처리된 후에 동일한 복원 조건을 적용한다.
    ///
    /// - Throws: 검색이나 지도가 바뀌거나 안내 관련 상태가 남으면 실패한다.
    func verifyReturn() throws {
      try check(model.routeState == .idle && model.progress == nil, "안내 재개")
      try check(model.routeFailureMessage == nil && model.routeCamera == nil, "경로 정보 잔존")
      try check(model.detailEntrySnapshot == nil && tracker.send == nil, "복귀 정보나 추적 잔존")
      try check(model.camera == camera, "지도 중심, 확대 또는 방향 변경")
      try check(model.region == region && model.lastRequest == request, "검색 기준 변경")
      try check(model.visiblePlaces == places && model.places == places, "마커와 목록 불일치")
      try check(model.selectedPlaceID == selected, "기존 선택 마커 변경")
      try check(
        model.isChromeVisible && model.isResultsSheetVisible == !retrying,
        "시트 상태 변경"
      )
      try check(model.resultsScrollOffset == 96.5 && search.count == 1, "스크롤 변경 또는 재검색")
    }

    try verifyReturn()
    try check(model.consumePendingCameraTarget() == camera, "종료 직후 지도 복원 요청 누락")

    await routes.respond(index, with: retrying ? .failure(.network) : .success(self.route))
    try await self.wait("지연 응답 처리 시간 초과") { pending == nil }
    try verifyReturn()
    try check(model.consumePendingCameraTarget() == nil, "지연 응답이 지도 재이동")

    if retrying {
      model.handleBlankMapTap()
      try check(model.isResultsSheetVisible && model.resultsScrollOffset == 96.5, "목록 재개 실패")
    }
  }
}
