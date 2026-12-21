import UIKit

/// 즐겨찾기 복귀와 마이페이지 기록에 실제 스토리보드 및 격리된 저장소를 사용한다.
extension IntegrationChecks {
  /// 상세에서 하트를 해제하고 목록 복귀 시 필터와 위치, 저장 범위를 검사한다.
  ///
  /// - Throws: 저장소 접근이나 화면 전환에 실패하면 오류를 전달한다.
  func checkSavedReturn() async throws {
    /// 전체 범위와 카페 필터의 결과가 다른 테스트 전용 저장소다.
    let store = try CoreDataFavoritesStore(
      storeURL: URL.temporaryDirectory.appending(path: "saved-return.sqlite")
    )

    for index in 0...20 {
      /// 카페 목록을 스크롤할 수 있도록 공원 하나와 카페 스무 곳을 준비한다.
      let place = Place(
        id: "saved-\(index)",
        name: index == 0 ? "테스트 공원" : "테스트 카페 \(index)",
        category: index == 0 ? "공원" : "카페",
        coordinate: SamplePlaceSearchService.center,
        distanceMeters: 120,
        details: nil,
        recommendation: nil
      )

      try store.save(place, recommendation: nil)
    }

    /// 즐겨찾기 탭의 실제 목록이다.
    let list = UIStoryboard(name: "Favorites", bundle: nil)
      .instantiateViewController(identifier: "Favorites") as FavoritesViewController

    list.viewModel = FavoritesViewModel(store: store)
    /// 필터에 가려진 장소까지 전달되는지 확인할 요청 범위다.
    var requested = [String]()
    list.onRequestSavedPlaces = { requested = $0 }
    list.preparePreviewDetail = { detail, place in
      detail.makeMapDisplay = { DetailMap() }
      detail.configure(
        with: place,
        isFavorite: true,
        onToggleFavorite: { try store.toggleFavorite($0) },
        onStartWalkingRoute: { _ in }
      )
    }
    self.navigation.pushViewController(list, animated: false)
    defer { self.navigation.popToRootViewController(animated: false) }
    try await self.wait { list.viewIfLoaded?.window != nil }
    list.view.layoutIfNeeded()
    /// 실제 카테고리 선택 경로를 사용한다.
    let categories = list.value(forKey: "categoryView") as! UICollectionView
    /// 장소 이름과 스크롤 위치를 확인할 표다.
    let table = list.value(forKey: "tableView") as! UITableView
    UIView.performWithoutAnimation {
      list.collectionView(categories, didSelectItemAt: IndexPath(item: 1, section: 0))
    }
    table.layoutIfNeeded()
    self.record(
      list.viewModel?.category == "카페" && table.numberOfRows(inSection: 0) == 20,
      "카페 필터 적용"
    )
    /// 목록 가운데에서 선택하는 상세 행이다.
    let path = IndexPath(row: 9, section: 0)
    table.scrollToRow(at: path, at: .middle, animated: false)
    table.layoutIfNeeded()
    /// 상세 화면 이탈 전 위치다.
    guard
      let first = table.indexPathsForVisibleRows?.first,
      let anchor = list.viewModel?.visibleFavorites[first.row].place.id
    else {
      throw CocoaError(.fileReadUnknown)
    }
    /// 삭제 후 다시 나타나면 안 되는 장소다.
    guard
      let removed = list.viewModel?.visibleFavorites[path.row].place.id
    else {
      throw CocoaError(.fileReadUnknown)
    }

    list.tableView(table, didSelectRowAt: path)
    try await self.wait {
      self.navigation.topViewController is PlaceDetailViewController
        && self.navigation.transitionCoordinator == nil
    }
    guard
      let detail = self.navigation.topViewController as? PlaceDetailViewController,
      let heart = detail.value(forKey: "favoriteButton") as? UIButton
    else {
      throw CocoaError(.fileReadUnknown)
    }

    heart.sendActions(for: .touchUpInside)
    self.navigation.popViewController(animated: false)
    try await self.wait { list.view.window != nil }
    table.layoutIfNeeded()
    self.record(
      list.viewModel?.category == "카페" && table.numberOfRows(inSection: 0) == 19
        && list.viewModel?.savedPlaceIDs.contains(removed) == false,
      "일반 상세 하트 해제 후 카페 필터와 남은 목록 유지"
    )
    self.record(
      first.row > 0 && table.indexPathsForVisibleRows?.first == first
        && list.viewModel?.visibleFavorites[first.row].place.id == anchor,
      "목록 복귀 시 맨 위에 보이던 장소 유지"
    )
    /// 저장한 곳 추천 버튼이 실제로 넘긴 장소만 검사한다.
    let saved = list.value(forKey: "savedButton") as! UIButton
    saved.sendActions(for: .touchUpInside)
    self.record(
      requested.count == 20 && requested.contains("saved-0")
        && requested == list.viewModel?.savedPlaceIDs,
      "저장한 곳 추천은 필터 밖 공원까지 포함하고 해제한 장소 제외"
    )
  }

  /// 같은 장소에서 지출이 다른 세 활동을 완료하고 월간 요약과 삭제 이후를 검사한다.
  ///
  /// - Throws: 기록 저장이나 마이페이지 전환에 실패하면 오류를 전달한다.
  func checkMonthlyHistory() async throws {
    /// 다른 검사의 취향 기록과 섞이지 않는 파일이다.
    let store = try FileActivityStore(
      fileURL: URL.temporaryDirectory.appending(path: "monthly-history.json")
    )

    /// 월 경계를 넘지 않도록 동일한 완료 시각을 사용한다.
    let now = Date()
    for cost: Int? in [nil, 0, 4500] {
      /// 같은 장소도 방문마다 별도 실행으로 기록한다.
      let id = UUID()

      /// 실제 지출과 다른 예상 비용을 넣어 집계에 포함되지 않는지 검사한다.
      let visit = ActivityExecution(
        executionID: id,
        placeID: "history-cafe",
        activityID: "reading",
        placeName: "온기 커피룸",
        activityName: "책 읽으며 쉬기",
        activityType: "rest",
        destination: SamplePlaceSearchService.center,
        estimatedCostKRWPerPerson: 9000,
        decidedAt: now.addingTimeInterval(-1200),
        needsReconfirmation: false,
        schedule: .init(
          origin: SamplePlaceSearchService.center,
          isEstimated: false,
          departureAt: now.addingTimeInterval(-1200),
          walkingSeconds: 0,
          activitySeconds: 1200,
          earliestArrivalAt: nil,
          latestArrivalAt: now,
          endAt: now,
          deadline: now.addingTimeInterval(1200)
        ),
        reminder: .init(requestID: UUID(), identifier: id.uuidString, mode: "off", fireAt: nil)
      )

      try store.replace(visit, replacing: nil)
      try store.complete(
        ActivityCompletion(
          executionID: id,
          completedAt: now,
          actualMinutes: 20,
          actualCostKRW: cost,
          rating: .good
        )!
      )
    }
    /// 앱과 같은 탭 전환을 사용하고 지도와 위치 서비스는 테스트 대역을 사용한다.
    guard
      let window = self.navigation.view.window,
      let tabs = UIStoryboard(name: "Main", bundle: nil)
        .instantiateInitialViewController() as? UITabBarController,
      let home = tabs.viewControllers?.first as? UINavigationController,
      let navigation = tabs.viewControllers?.last as? UINavigationController,
      let page = navigation.viewControllers.first as? MyPageViewController
    else {
      throw CocoaError(.fileReadUnknown)
    }

    /// 홈과 마이페이지 사이의 실제 연결을 검사한다.
    let coordinator = AppCoordinator(
      tabBarController: tabs,
      dependencies: AppDependencies(
        placeSearchService: SamplePlaceSearchService(),
        walkingRouteService: DecisionRoute(),
        locationService: DecisionLocation(),
        mapDisplayFactory: { DetailMap() }
      )
    )

    /// 검사용 앱의 원래 설정을 복원한다.
    let original = (MyPagePreferences.theme, MyPagePreferences.textSize)
    defer {
      MyPagePreferences.theme = original.0
      MyPagePreferences.textSize = original.1
      window.rootViewController = self.navigation
      withExtendedLifetime(coordinator) {}
    }
    MyPagePreferences.theme = .dark
    MyPagePreferences.textSize = .large
    page.activityStore = store
    coordinator.start()
    window.rootViewController = tabs
    try await self.wait { home.viewIfLoaded?.window != nil }
    guard
      let map = home.topViewController as? MainMapViewController,
      let integration = map.coordinator
    else {
      throw CocoaError(.fileReadUnknown)
    }

    tabs.selectedViewController = home
    try await self.wait { map.viewIfLoaded?.window != nil && tabs.transitionCoordinator == nil }
    map.viewModel.selectRegion(
      SearchRegion(id: "test", name: "성수역", center: SamplePlaceSearchService.center)
    )
    integration.openSavedRecommendations(["saved-test"])
    try await self.wait {
      home.topViewController is QuickSearchConditionsViewController
        && home.transitionCoordinator == nil
    }
    self.record(true, "저장 장소 추천 조건 진입")
    (home.topViewController as? QuickSearchConditionsViewController)?.onSubmit?(.init())
    try await self.wait { map.viewModel.currentActivitySearch?.includedIDs == ["saved-test"] }
    self.record(true, "저장 장소 추천 요청에 대상 ID 전달")
    try await self.wait { home.transitionCoordinator == nil && map.viewModel.waitStage == nil }
    map.viewModel.closeSheet()
    try await self.wait { map.presentedViewController == nil }
    tabs.selectedViewController = navigation
    try await self.wait { page.viewIfLoaded?.window != nil && tabs.transitionCoordinator == nil }
    /// 마이페이지에 표시되는 월간 요약을 읽는 버튼이다.
    let button = page.value(forKey: "activityButton") as! UIButton
    self.record(button.accessibilityValue == "이번 달 3회 · 총 60분", "마이페이지 월간 합계")
    button.sendActions(for: .touchUpInside)
    try await self.wait {
      navigation.topViewController is ActivityHistoryViewController
        && navigation.transitionCoordinator == nil
    }
    guard
      let history = navigation.topViewController as? ActivityHistoryViewController
    else {
      throw CocoaError(.fileReadUnknown)
    }

    /// 요약 카드와 전체 기록을 함께 표시하는 표다.
    let table = history.tableView!
    table.layoutIfNeeded()
    /// 월간 상세 화면에 집계를 보내는 첫 행이다.
    let path = IndexPath(row: 0, section: 0)
    guard
      let cell = table.cellForRow(at: path) as? ActivityHistoryCell
    else {
      throw CocoaError(.fileReadUnknown)
    }

    self.record(
      cell.titleLabel.text == "3회 완료 · 총 60분" && table.numberOfRows(inSection: 1) == 3,
      "내 활동 기록과 마이페이지 합계 일치"
    )
    try self.captureFeedback(history, name: "activity-history")
    history.tableView(table, didSelectRowAt: path)
    try await self.wait {
      navigation.topViewController is MonthlySummaryViewController
        && navigation.transitionCoordinator == nil
    }
    guard
      let month = navigation.topViewController as? MonthlySummaryViewController
    else {
      throw CocoaError(.fileReadUnknown)
    }

    try self.captureFeedback(month, name: "monthly")
    /// 요약 화면의 첫 카드와 저장소 재조회 결과다.
    let card = month.tableView.cellForRow(at: path) as? MonthlyOverviewCell
    self.record(
      card?.headlineLabel.text == "활동 3회 완료" && card?.findButton.isHidden == true,
      "월간 요약 진입과 완료 횟수 표시"
    )

    /// 스크롤 밖의 통계도 실제 셀에 적용한 문구로 대조한다.
    let expenses = (0..<3).map { index in
      /// 지출 합계, 지출 입력, 무료 활동 순서로 읽는다.
      let row = IndexPath(row: index, section: 2)
      return (month.tableView(month.tableView, cellForRowAt: row) as? MonthlyMetricCell)?
        .valueLabel.text
    }

    self.record(
      card?.detailLabel.text == "현장 활동 60분 · 평균 20분"
        && expenses == ["4,500원", "2회", "1회"],
      "월간 요약에 실제 시간과 지출·무료 횟수 표시"
    )
    /// 월간 화면이 같은 저장소에서 다시 읽은 집계다.
    let delivered = month.summaryForMonth?(now)
    self.record(
      delivered?.freeCount == 1 && delivered?.expenseCount == 2
        && delivered?.totalCostKRW == 4500 && delivered?.firstVisitCount == 1
        && delivered?.averageMinutes == 20 && delivered?.completedCount == 3,
      "월간 화면 전달값에서 무료·미입력 구분과 중복 방문 집계"
    )
    navigation.popViewController(animated: false)
    try await self.wait { history.view.window != nil }
    /// 요약과 달리 삭제가 가능한 첫 번째 방문 행이다.
    let visit = IndexPath(row: 0, section: 1)
    /// 끝까지 밀어도 삭제를 자동 실행하지 않는 설정이다.
    let swipe = history.tableView(table, trailingSwipeActionsConfigurationForRowAt: visit)
    self.record(
      swipe?.actions.first?.style == .destructive
        && swipe?.performsFirstActionWithFullSwipe == false
        && history.tableView(table, contextMenuConfigurationForRowAt: visit, point: .zero) != nil
        && history.tableView(table, trailingSwipeActionsConfigurationForRowAt: path) == nil
        && history.tableView(table, contextMenuConfigurationForRowAt: path, point: .zero) == nil,
      "완료 기록에만 스와이프와 길게 누르기 삭제 제공"
    )
    for record in store.records() {
      history.deleteRecord(executionID: record.completion.executionID)

      /// 연속 삭제해도 한 창에는 최신 안내만 남아야 한다.
      let banners = history.view.window?.subviews.filter { view in
        view.accessibilityIdentifier == "result.banner"
      }

      self.record(
        banners?.count == 1 && banners?.first?.subviews.contains { view in
          (view as? UILabel)?.text == "활동 기록을 삭제했어요"
        } == true,
        "기록 삭제 후 공통 안내 한 개 표시"
      )
      table.layoutIfNeeded()
      /// 화면을 벗어나지 않고 집계와 행 수를 대조한다.
      let remaining = store.records().count
      /// 마지막 삭제 후에도 월간 요약 행은 남는다.
      let header = table.cellForRow(at: path) as? ActivityHistoryCell

      /// 완료 기록이 없는 경우의 안내를 포함한 기대 문구다.
      let expected = remaining == 0 ? "이번 달 완료한 활동이 없어요"
        : "\(remaining)회 완료 · 총 \(remaining * 20)분"

      self.record(
        header?.titleLabel.text == expected
          && (remaining == 0 ? table.numberOfSections == 1
            : table.numberOfRows(inSection: 1) == remaining),
        "개별 삭제 직후 남은 기록과 요약 일치 \(remaining)건"
      )
    }
    navigation.pushViewController(month, animated: false)
    try await self.wait { month.view.window != nil }
    /// 다른 화면이 완전히 열린 뒤에만 삭제하고 복귀한다.
    let editor = UIViewController()
    navigation.pushViewController(editor, animated: true)
    try await self.wait {
      editor.viewIfLoaded?.window != nil && navigation.transitionCoordinator == nil
    }
    try store.clearHistory()
    navigation.popViewController(animated: true)
    try await self.wait { month.view.window != nil && navigation.transitionCoordinator == nil }
    try self.captureFeedback(month, name: "monthly-empty")
    /// 삭제 후 재조회된 첫 활동 찾기 버튼이다.
    let empty = month.tableView.cellForRow(at: path) as? MonthlyOverviewCell
    self.record(
      empty?.headlineLabel.text == "완료한 활동이 없어요" && empty?.findButton.isHidden == false,
      "월간 화면 복귀 시 기록 삭제 반영"
    )
    empty?.findButton.sendActions(for: .touchUpInside)
    try await self.wait {
      tabs.selectedViewController === home && tabs.transitionCoordinator == nil
        && home.transitionCoordinator == nil
    }
    self.record(
      home.topViewController is QuickSearchConditionsViewController,
      "첫 활동 찾기에서 홈 탭 추천 조건 화면 진입"
    )
    if let conditions = home.topViewController as? QuickSearchConditionsViewController {
      try self.captureFeedback(conditions, name: "first-activity")
      conditions.onSubmit?(.init())
      try await self.wait {
        home.topViewController === map && map.viewModel.currentActivitySearch != nil
          && map.viewModel.currentActivitySearch?.includedIDs == nil
      }
      self.record(true, "첫 활동 찾기 일반 추천에서 이전 저장 장소 ID 제외")
      try await self.wait { home.transitionCoordinator == nil && map.viewModel.waitStage == nil }
      map.viewModel.closeSheet()
      try await self.wait { map.presentedViewController == nil }
    }
    tabs.selectedViewController = navigation
    try await self.wait { month.view.window != nil && tabs.transitionCoordinator == nil }
    navigation.popToViewController(page, animated: false)
    try await self.wait { page.view.window != nil }
    self.record(
      button.accessibilityValue == "이번 달 완료한 활동이 없어요"
        && MyPagePreferences.theme == .dark && MyPagePreferences.textSize == .large,
      "삭제 후 월간 요약 초기화와 테마·글자 크기 유지"
    )
  }
}
