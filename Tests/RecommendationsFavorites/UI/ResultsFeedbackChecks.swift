import UIKit

/// 기기 시각에 맞춰 만료되지 않은 추천 10개를 응답한다.
private struct FeedbackSearch {
  /// 저장과 숨김을 검사할 원본 후보들이다.
  let places: [Place]
}

/// 피드백 검증용 장소 목록을 반환한다.
extension FeedbackSearch: PlaceSearchService {
  /// 실제 서버에 접속하지 않고 정해진 순서로 응답한다.
  ///
  /// - Parameter request: 메인 지도가 제출한 조건이다.
  /// - Returns: 테스트 후보 10개다.
  /// - Throws: 서비스 규약상 오류를 전달할 수 있으며 이 테스트에서는 항상 성공한다.
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    PlaceSearchResponse(places: self.places)
  }
}

/// 추천 목록에서 전달된 관심 없음 신호와 저장 상태를 함께 검사한다.
extension IntegrationChecks {
  /// 저장한 곳에서 다른 활동을 추천받아도 목록과 상세 하트를 일치시킨다.
  ///
  /// - Parameters:
  ///   - place: 새 활동이 붙은 추천 장소다.
  ///   - deadline: 추천이 유효한 마감 시각이다.
  /// - Throws: 저장소나 화면 연결을 준비하지 못하면 발생한다.
  private func checkSavedHeart(place: Place, deadline: Date) async throws {
    /// 같은 장소에 과거 활동을 저장한 독립 저장소다.
    let store = try CoreDataFavoritesStore(
      storeURL: URL.temporaryDirectory.appending(path: "saved-heart.sqlite")
    )

    /// 추천 활동만 달라진 경우를 재현할 이전 기록이다.
    let previous = Recommendation(
      activityName: "책 읽기",
      estimatedDurationSeconds: 900,
      estimatedCostKRWPerPerson: 3000
    )

    try store.save(place, recommendation: previous)

    /// 실제 결과 시트와 상세에 같은 검색 상태를 전달한다.
    let coordinator = MainMapCoordinator(
      navigationController: UINavigationController(),
      dependencies: AppDependencies(
        placeSearchService: FeedbackSearch(places: [place]),
        favoritesStore: store,
        walkingRouteService: DecisionRoute(),
        locationService: DecisionLocation(),
        mapDisplayFactory: { DetailMap() }
      )
    )

    /// 저장 장소 범위를 지정해 새 추천을 요청한다.
    let map = MainMapViewController()
    coordinator.start(with: map)
    map.viewModel.submitActivitySearch(
      ActivitySearchInput(criteria: .init(), deadline: deadline, includedIDs: [place.id]),
      center: SamplePlaceSearchService.center
    )
    try await self.wait { !map.viewModel.places.isEmpty }

    /// 하트와 저장소를 연결한 결과 시트다.
    let sheet = UIStoryboard(name: "SearchResults", bundle: nil)
      .instantiateViewController(identifier: "SearchResults") as SearchResultsViewController

    sheet.viewModel = map.viewModel
    sheet.coordinator = coordinator
    self.navigation.pushViewController(sheet, animated: false)
    defer { self.navigation.popViewController(animated: false) }
    try await self.wait { sheet.viewIfLoaded?.window != nil }
    sheet.view.layoutIfNeeded()
    /// 첫 행에 표시한 실제 하트다.
    let table = sheet.value(forKey: "resultsTableView") as! UITableView
    guard
      let cell = table.cellForRow(at: IndexPath(row: 0, section: 0)),
      let heart = cell.value(forKey: "favoriteButton") as? UIButton
    else {
      throw CocoaError(.fileReadUnknown)
    }

    if !UIAccessibility.isReduceMotionEnabled && !UIAccessibility.isVoiceOverRunning
      && !sheet.traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
      /// 첫 안내가 끝나면 별도 버튼 영역을 남기지 않는다.
      let hint = cell.value(forKey: "swipeHint") as! UIView

      try await Task.sleep(for: .milliseconds(580))

      self.record(!hint.isHidden, "첫 행에 스와이프 안내 노출")
      try self.captureFeedback(sheet, name: "swipe-hint")
      try await self.wait { hint.isHidden }
      self.record(table.numberOfRows(inSection: 0) == 1, "안내가 끝나도 추천 유지")
    }
    /// 같은 장소를 연 추천 상세다.
    let detail = RecommendationDetailViewController()
    coordinator.prepareRecommendationDetail(detail, place: place)
    /// 상세에 전달된 최초 하트 상태다.
    let filled = try detail.viewModel?.isSaved()
    self.record(filled == true && heart.accessibilityLabel == "즐겨찾기 취소", "다른 활동도 채운 하트")
    heart.sendActions(for: .touchUpInside)
    /// 저장 장소 ID가 요청에 남아 있어도 삭제를 반영해야 한다.
    let removed = try store.loadFavorites().isEmpty
    self.record(removed && heart.accessibilityLabel == "즐겨찾기에 추가", "저장 장소 하트 해제")
    heart.sendActions(for: .touchUpInside)
    /// 다시 저장한 활동은 이번 추천 내용이다.
    let latest = try store.loadFavorites()
    self.record(
      latest.count == 1 && latest.first?.includes(place) == true
        && heart.accessibilityLabel == "즐겨찾기 취소",
      "저장 장소 하트 재선택 시 최신 활동 한 건 저장"
    )
  }

  /// 별도 시뮬레이터의 실제 결과 시트에서 하트 저장과 관심 없음 처리를 구분한다.
  ///
  /// - Parameter store: 검사용 앱의 즐겨찾기 저장소다.
  /// - Throws: 시트 표시 또는 저장소 사용이 실패하면 오류를 전달한다.
  func checkResultsFeedback(store: CoreDataFavoritesStore) async throws {
    /// 모든 활동이 끝날 수 있는 공통 마감 시각이다.
    let deadline = Date().addingTimeInterval(1800)

    /// 첫 세 장소의 저장 가점 합계가 관심 없음 한 번으로 상쇄된다.
    let places = (1...10).map { rank in
      Place(
        id: "test-\(rank)",
        name: rank == 3 ? "여러 줄로 표시되는 긴 장소 이름을 가진 테스트 카페" : "테스트 카페 \(rank)",
        category: "카페",
        coordinate: SamplePlaceSearchService.center,
        distanceMeters: 100,
        details: nil,
        recommendation: Recommendation(
          activityID: "rest-\(rank)",
          activityType: "rest",
          activityName: "쉬기",
          rank: rank,
          walkingDurationSeconds: 60,
          estimatedDurationSeconds: 600,
          estimatedCostKRWPerPerson: rank * 1000,
          latestArrivalAt: deadline.addingTimeInterval(-600)
        )
      )
    }

    try await self.checkSavedHeart(place: places[0], deadline: deadline)

    for height in [BottomSheetTransition.Height.medium, .large] {
      for rank in [2, 5] {
        try await self.checkScroll(
          height: height,
          rank: rank,
          places: places,
          deadline: deadline,
          store: store
        )
      }
    }

    /// 결과 시트가 쓰는 시뮬레이터 전용 활동 기록이다.
    let activities = try FileActivityStore.shared.get()
    try activities.setPreferencesEnabled(true)
    for place in places.prefix(3) {
      try store.save(place, recommendation: place.recommendation)
    }
    /// 사용자가 숨기기 전 선호 유형이다.
    let before = try activities.preferredTypes(from: store, at: Date())
    self.record(before == ["rest"], "휴식 장소 세 곳 저장 후 선호 유형 반영")

    /// 실제 지도 모델을 사용하고 외부 통신만 대체한다.
    let model = MainMapViewModel(
      placeSearchService: FeedbackSearch(places: places),
      walkingRouteService: DecisionRoute()
    )

    model.submitActivitySearch(
      ActivitySearchInput(criteria: .init(), deadline: deadline, includedIDs: nil),
      center: SamplePlaceSearchService.center
    )
    try await self.wait { model.showsRecommendationPages && !model.places.isEmpty }

    /// 실제 결과 시트의 스토리보드 연결을 사용한다.
    let sheet = UIStoryboard(name: "SearchResults", bundle: nil)
      .instantiateViewController(identifier: "SearchResults") as SearchResultsViewController

    sheet.viewModel = model
    /// 결과 시트가 외부로 전달한 마지막 목록이다.
    var reported: RecommendationResultsPage?
    sheet.onPageChange = { reported = $0 }
    self.navigation.pushViewController(sheet, animated: false)
    defer {
      self.navigation.popViewController(animated: false)
      model.resetPlaceSearch()
    }
    try await self.wait { sheet.viewIfLoaded?.window != nil }
    sheet.view.layoutIfNeeded()
    /// 첫 행의 스와이프 동작을 확인한다.
    let table = sheet.value(forKey: "resultsTableView") as! UITableView
    table.layoutIfNeeded()
    /// 추천 목록 첫 번째 행의 위치다.
    let first = IndexPath(row: 0, section: 0)
    guard
      let cell = table.cellForRow(at: first),
      let config = sheet.tableView(table, trailingSwipeActionsConfigurationForRowAt: first),
      let hide = config.actions.first
    else {
      throw CocoaError(.fileReadUnknown)
    }

    self.record(
      table.numberOfRows(inSection: 0) == 3 && hide.title == "관심 없음"
        && hide.image == nil && !config.performsFirstActionWithFullSwipe,
      "첫 세 후보와 직접 눌러야 실행되는 스와이프"
    )
    self.record(
      cell.accessibilityLabel == "쉬기, 테스트 카페 1, 총 11분 · 1인 1,000원",
      "활동과 장소, 총 소요 시간과 1인 비용만 표시"
    )
    self.record(
      cell.accessibilityCustomActions?.contains { $0.name == "관심 없음" } == true,
      "관심 없음 접근성 동작 제공"
    )
    try self.captureFeedback(sheet, name: "before-hide")
    model.selectPlace(id: places[0].id)
    hide.handler(hide, cell) { _ in }
    try self.captureFeedback(sheet, name: "after-hide")
    self.record(
      reported?.hiddenPlaceIDs == [places[0].id]
        && reported?.visiblePlaceIDs == places[1...3].map(\.id),
      "관심 없음 후 4위 보충과 숨김 ID 전달"
    )
    self.record(
      model.visiblePlaces.map(\.id) == places[1...3].map(\.id) && model.selectedPlaceID == nil,
      "지도 마커도 2·3·4위로 교체되고 숨긴 선택 해제"
    )
    self.record(
      model.recommendationContext(for: places[1])?.candidates == Array(places.dropFirst()),
      "상세 절약 대안에서 숨긴 1위 제외"
    )
    /// 사용자 선호 점수만 바뀌고 하트는 보존되어야 한다.
    let after = try activities.preferredTypes(from: store, at: Date())
    /// 숨기기 전과 동일한 장소인지 확인한다.
    let saved = try store.loadFavorites()
    self.record(after == nil, "결과 시트 관심 없음이 실제 취향 계산에 반영")
    self.record(
      Set(saved.map(\.place.id)) == Set(places.prefix(3).map(\.id)),
      "관심 없음 이후에도 즐겨찾기 유지"
    )
    /// 더보기는 숨긴 장소를 제외한 나머지만 표시한다.
    let more = sheet.value(forKey: "moreRecommendationsButton") as! UIButton
    more.sendActions(for: .touchUpInside)
    model.prepareForDetailEntry()
    model.restoreAfterDetail()
    self.record(
      model.recommendationPage == reported && model.visiblePlaces == Array(places.dropFirst()),
      "상세 복귀 후 펼친 마커와 숨김 상태 유지"
    )
    self.record(
      reported?.visiblePlaceIDs == places.dropFirst().map(\.id)
        && table.numberOfRows(inSection: 0) == 9,
      "더보기 후 숨긴 장소 제외와 원래 순서 유지"
    )
    try store.save(places[3], recommendation: places[3].recommendation)
    try activities.setPreferencesEnabled(false)
    table.layoutIfNeeded()
    guard
      let next = table.cellForRow(at: IndexPath(row: 0, section: 0)),
      let second = sheet.tableView(table, trailingSwipeActionsConfigurationForRowAt: first)?
        .actions.first
    else {
      throw CocoaError(.fileReadUnknown)
    }
    second.handler(second, next) { _ in }
    self.record(
      reported?.visiblePlaceIDs == places.dropFirst(2).map(\.id),
      "취향 미동의 중에도 목록에서는 숨김"
    )
    try activities.setPreferencesEnabled(true)
    /// 네 곳 저장과 최초 숨김만 계산하면 휴식 점수가 1점 남는다.
    let restored = try activities.preferredTypes(from: store, at: Date())
    self.record(restored == ["rest"], "재동의 후 미동의 기간의 숨김은 감점하지 않음")

    // 남은 후보를 모두 숨겨도 마감 전에는 시트가 유지되고 새로운 곳 추천을 안내한다.
    for _ in 0..<places.count {
      table.layoutIfNeeded()
      guard
        let cell = table.cellForRow(at: IndexPath(row: 0, section: 0)),
        let hide = sheet.tableView(table, trailingSwipeActionsConfigurationForRowAt: first)?
          .actions.first
      else {
        break
      }
      hide.handler(hide, cell) { _ in }
    }
    sheet.view.layoutIfNeeded()
    /// 모든 후보를 숨긴 뒤 보여야 하는 새 추천 요청 버튼이다.
    let newPlaces = sheet.value(forKey: "newPlacesButton") as! UIButton
    self.record(
      table.numberOfRows(inSection: 0) == 0 && model.isResultsSheetVisible,
      "모든 후보를 숨겨도 결과 시트 유지"
    )
    self.record(!newPlaces.isHidden, "모든 후보를 숨기면 새로운 곳 추천 표시")
    model.handleBlankMapTap()
    model.handleBlankMapTap()
    self.record(model.isResultsSheetVisible, "후보 소진 후 빈 곳 탭으로 시트 접기와 열기")
  }

  /// 상세 복귀와 숨김 전후에 같은 순번의 카드가 화면에서 움직이지 않는지 확인한다.
  ///
  /// - Parameters:
  ///   - height: 표시할 시트 높이다.
  ///   - rank: 상세로 열고 숨길 추천 순번이다.
  ///   - places: 순위가 고정된 추천 장소다.
  ///   - deadline: 활동 마감 시각이다.
  ///   - store: 상세 화면의 테스트 저장소다.
  /// - Throws: 시트가 열리지 않거나 카드에 접근할 수 없으면 오류를 전달한다.
  private func checkScroll(
    height: BottomSheetTransition.Height,
    rank: Int,
    places: [Place],
    deadline: Date,
    store: CoreDataFavoritesStore
  ) async throws {
    /// 상세 화면과 재생성한 시트가 공유하는 탐색 상태다.
    let model = MainMapViewModel(
      placeSearchService: FeedbackSearch(places: places),
      walkingRouteService: DecisionRoute()
    )

    model.submitActivitySearch(
      ActivitySearchInput(criteria: .init(), deadline: deadline, includedIDs: nil),
      center: SamplePlaceSearchService.center
    )
    try await self.wait { model.showsRecommendationPages && !model.places.isEmpty }
    if rank > 3 {
      model.showMoreRecommendations()
    }

    /// 지도에서 사용하는 시트 전환 방식이다.
    let transition = BottomSheetTransition()

    /// 같은 높이로 결과 시트를 다시 생성한다.
    ///
    /// - Returns: 표시된 시트의 결과 목록이다.
    /// - Throws: 목록 표시 대기가 취소되면 오류를 전달한다.
    func presentResults() async throws -> UITableView {
      /// 복귀할 때마다 새로 생성되는 결과 화면이다.
      let sheet = UIStoryboard(name: "SearchResults", bundle: nil)
        .instantiateViewController(identifier: "SearchResults") as SearchResultsViewController

      sheet.viewModel = model
      transition.configure(sheet, height: height)
      self.navigation.present(sheet, animated: false)
      try await self.wait { sheet.viewIfLoaded?.window != nil }

      try await Task.sleep(for: .milliseconds(150))

      sheet.view.layoutIfNeeded()
      return sheet.value(forKey: "resultsTableView") as! UITableView
    }

    /// 상세 화면을 열기 전의 결과 목록이다.
    let table = try await presentResults()

    /// 상세로 열고 다시 숨길 대상의 위치다.
    let index = IndexPath(row: rank - 1, section: 0)

    for row in 0...index.row {
      table.scrollToRow(at: IndexPath(row: row, section: 0), at: .top, animated: false)
      table.layoutIfNeeded()
    }

    /// 시트가 클 때는 목록 끝을 넘어 당긴 상태에서 상세로 진입하지 않는다.
    let bottom = table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom

    table.contentOffset.y = max(
      -table.adjustedContentInset.top,
      min(table.contentOffset.y + 24, bottom)
    )
    table.layoutIfNeeded()

    /// 목록 상단 기준 카드의 세로 위치이며 단위는 포인트다.
    let before = table.rectForRow(at: index).minY - table.contentOffset.y

    table.delegate?.tableView?(table, didSelectRowAt: index)
    self.navigation.dismiss(animated: false)
    model.prepareForDetailEntry()

    /// 실제 상세 스토리보드에서 지도만 모의 객체로 교체한다.
    let detail = UIStoryboard(name: "RecommendationDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "RecommendationDetail")
      as! RecommendationDetailViewController

    /// 선택한 추천 장소다.
    let place = places[index.row]

    detail.viewModel = .init(
      place: place,
      store: store,
      context: model.recommendationContext(for: place)
    )
    detail.makeMapDisplay = { DetailMap() }
    self.navigation.pushViewController(detail, animated: false)
    try await self.wait { detail.viewIfLoaded?.window != nil }
    self.navigation.popViewController(animated: false)
    model.restoreAfterDetail()

    /// 복귀한 결과 목록이다.
    let restored = try await presentResults()

    defer { self.navigation.dismiss(animated: false) }

    /// 상세 복귀 후 카드의 세로 위치이며 단위는 포인트다.
    let after = restored.rectForRow(at: index).minY - restored.contentOffset.y
    self.record(
      abs(before - after) < 1 && restored.cellForRow(at: index) != nil,
      "\(height) \(rank)번 상세 복귀 위치 \(before) → \(after)"
    )

    restored.scrollToRow(at: index, at: .top, animated: false)
    restored.layoutIfNeeded()
    guard
      let cell = restored.cellForRow(at: index),
      let hide = restored.delegate?.tableView?(
        restored,
        trailingSwipeActionsConfigurationForRowAt: index
      )?.actions.first
    else {
      throw CocoaError(.fileReadUnknown)
    }

    /// 관심 없음 처리 직전 카드 위치이며 단위는 포인트다.
    let original = cell.frame.minY - restored.contentOffset.y
    /// 행이 줄어들기 전의 실제 스크롤 위치다.
    let priorOffset = restored.contentOffset.y
    hide.handler(hide, cell) { _ in }

    try await Task.sleep(for: .milliseconds(150))

    restored.layoutIfNeeded()

    /// 다음 후보가 채운 자리의 세로 위치이며 단위는 포인트다.
    let replacement = restored.rectForRow(at: index).minY - restored.contentOffset.y

    /// 마지막 행을 넘어 빈 공간이 생기는 경우에만 새 목록 끝까지 위치를 보정한다.
    let limit = max(
      -restored.adjustedContentInset.top,
      restored.contentSize.height - restored.bounds.height + restored.adjustedContentInset.bottom
    )

    /// 목록 끝에서는 줄어든 스크롤 범위만큼 다음 행이 아래로 이동한다.
    let expected = original + max(0, priorOffset - limit)
    self.record(
      abs(expected - replacement) < 1 && model.places[index.row].id == places[index.row + 1].id,
      "\(height) \(rank)번 관심 없음 위치 \(original) → \(replacement)"
    )
  }

  /// 현재 화면과 같은 화면의 다크 모드를 차례로 기록한다.
  ///
  /// - Parameters:
  ///   - sheet: 검사 중인 화면이다.
  ///   - name: 저장할 파일 이름이다.
  /// - Throws: 이미지 저장에 실패하면 오류를 전달한다.
  func captureFeedback(_ sheet: UIViewController, name: String) throws {
    /// 검사가 끝난 후 복원할 기존 화면 모드다.
    let original = sheet.overrideUserInterfaceStyle
    defer { sheet.overrideUserInterfaceStyle = original }

    try self.saveScreen(sheet, name: name)
    sheet.overrideUserInterfaceStyle = .dark
    try self.saveScreen(sheet, name: name + "-dark")
  }

  /// 현재 화면을 원래 크기의 파일로 저장한다.
  ///
  /// - Parameters:
  ///   - sheet: 표시 중인 화면이다.
  ///   - name: 파일 확장자를 제외한 캡처 이름이다.
  /// - Throws: 이미지 파일을 저장할 수 없으면 오류를 전달한다.
  private func saveScreen(_ sheet: UIViewController, name: String) throws {
    sheet.view.layoutIfNeeded()

    /// 현재 화면만 담은 검수용 이미지다.
    let image = UIGraphicsImageRenderer(bounds: sheet.view.bounds).image { _ in
      sheet.view.drawHierarchy(in: sheet.view.bounds, afterScreenUpdates: true)
    }

    try image.pngData()?.write(to: URL.documentsDirectory.appending(path: name + ".png"))
  }
}
