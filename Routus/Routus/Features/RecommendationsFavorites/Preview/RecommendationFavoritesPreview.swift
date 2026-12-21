import UIKit

/// 미리보기 탭과 추천 화면 사이의 전환을 관리한다.
final class RecommendationFavoritesPreview: UITabBarController {
  /// 스토리보드의 첫 번째 탭에 연결된 지도 내비게이션 컨트롤러다.
  private var navigation: UINavigationController {
    self.viewControllers![0] as! UINavigationController
  }

  /// 지도 탭의 루트로 연결된 지도 화면이다.
  private var browse: RecommendationPreviewMapViewController {
    self.navigation.viewControllers[0] as! RecommendationPreviewMapViewController
  }

  /// 공유 저장소로 기능 화면을 생성한다.
  private var screens: RecommendationFavoritesScreens?
  /// 실제 활동을 교체하지 않는 미리보기 전용 저장소다.
  private var previewStore: FileActivityStore?
  /// 지도에서 닫았다가 다시 열 수 있는 결과 시트다.
  private var resultSheet: UINavigationController?
  /// 화면 가장자리에 붙는 추천 미리보기 결과 시트 전환이다.
  private let resultTransition = BottomSheetTransition()
  /// 마지막으로 적용한 추천 조건이다.
  private var criteria = RecommendationCriteria()

  /// 조건을 수정하는 동안에만 유지할 저장 장소 범위다.
  private var savedScope: [String]?
  /// 샘플 검색을 제출한 순간에 정한 마감이다.
  private var previewDeadline: Date?

  /// 미리보기 저장소를 열고 탭과 샘플을 준비한다.
  override func viewDidLoad() {
    super.viewDidLoad()

    /// 미리보기에서 사용할 즐겨찾기 데이터베이스 위치다.
    let url = URL.applicationSupportDirectory
      .appendingPathComponent("RoutusPreview")
      .appendingPathComponent("Favorites.sqlite")

    do {
      /// 모든 미리보기 화면이 공유하는 저장소다.
      let store = try CoreDataFavoritesStore(storeURL: url)
      /// 같은 저장소를 사용하도록 구성한 화면 생성기다.
      let screens = RecommendationFavoritesScreens(store: store)
      self.previewStore = try FileActivityStore(
        fileURL: url.deletingLastPathComponent().appendingPathComponent("PreviewActivities.json")
      )
      self.screens = screens
      self.configureTabs(screens)
      self.prepareSampleFavorites(in: store)
    } catch {
      self.view.backgroundColor = .systemBackground
    }
  }

  /// 저장소를 열지 못했을 때 사용자에게 안내한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    if self.screens == nil {
      self.showRoutusMessage("미리보기 저장소를 열지 못했어요")
      return
    }

    do {
      try self.browse.reviewCoordinator?.askIfOverdue(from: self, at: Date())
    } catch {
      self.showRoutusMessage("진행 중인 활동을 읽지 못했어요.")
    }
  }

  /// 지도와 즐겨찾기 및 마이페이지 탭을 구성한다.
  ///
  /// - Parameter screens: 화면 전환에 사용할 추천·즐겨찾기 화면 생성기.
  private func configureTabs(_ screens: RecommendationFavoritesScreens) {
    if let store = self.previewStore {
      /// 미리보기 완료 기록이 실제 사용자의 기록과 섞이지 않도록 분리한다.
      let profile = self.viewControllers?[2] as? UINavigationController
      (profile?.viewControllers.first as? MyPageViewController)?.activityStore = store
      self.browse.activeID = store.activeExecution()?.executionID
      self.browse.reviewCoordinator = ActivityReviewCoordinator(
        store: store,
        cancelReminder: { _ in },
        didFinish: { [weak self] id in
          if self?.browse.activeID == id {
            self?.browse.activeID = nil
          }
        }
      )
    }
    self.browse.onReviewRequested = { [weak self] in self?.openReview(for: $0) }
    self.browse.onMapTap = { [weak self] in self?.toggleResultSheet() }
    self.browse.onRequestRecommendation = { [weak self] in self?.restoreConditions() }
    /// 두 번째 탭의 루트는 즐겨찾기 스토리보드를 참조한다.
    let saved = self.viewControllers![1] as! UINavigationController
    /// 즐겨찾기 목록에서 추천 화면과 같은 저장소를 사용한다.
    let favorites = saved.viewControllers[0] as! FavoritesViewController
    favorites.viewModel = FavoritesViewModel(store: screens.store)
    favorites.preparePreviewDetail = { detail, place in
      detail.configure(
        with: place,
        isFavorite: true,
        onToggleFavorite: { try screens.store.toggleFavorite($0) },
        onStartWalkingRoute: { [weak detail] _ in
          detail?.showRoutusMessage("길찾기는 실제 앱에서 이용할 수 있어요.")
        }
      )
    }
    favorites.onRequestSavedPlaces = { [weak self, weak saved] ids in
      guard let self, let saved else { return }

      /// 저장 당시 조건과 무관하게 새 조건을 받는다.
      let input = screens.conditions(criteria: RecommendationCriteria()) {
        [weak self, weak saved] criteria in
        guard let self else { return }

        saved?.popToRootViewController(animated: false)
        self.navigation.popToRootViewController(animated: false)
        self.selectedIndex = 0
        self.criteria = criteria
        self.runSampleSearch(criteria, includedIDs: ids)
      }

      saved.pushViewController(input, animated: true)
    }
    self.navigation.tabBarItem.selectedImage = UIImage(systemName: "map.fill")
    saved.tabBarItem.selectedImage = UIImage(systemName: "heart.fill")
    self.viewControllers?[2].tabBarItem.selectedImage = UIImage(
      systemName: "person.crop.circle.fill"
    )
    self.tabBar.tintColor = .routusTint
  }

  /// 최초 실행 시 비어 있는 미리보기 저장소에 예시 장소를 채운다.
  ///
  /// 사용자가 삭제한 예시가 다시 생기지 않도록 초기 추가 여부를 기록한다.
  ///
  /// - Parameter store: 예시 장소를 저장할 미리보기 저장소.
  private func prepareSampleFavorites(in store: FavoritesStore) {
    /// 샘플 추가를 이미 시도해 완료했는지 기록하는 설정 키다.
    let seededKey = "routus.preview.favoritesSeeded"
    guard !UserDefaults.standard.bool(forKey: seededKey) else { return }

    Task {
      do {
        if try store.loadFavorites().isEmpty {
          /// 예시 즐겨찾기를 가져올 샘플 검색 서비스다.
          let sample = SamplePlaceSearchService()

          /// 추천 정보와 함께 샘플을 조회할 요청이다.
          let request = PlaceSearchRequest.conditions(
            center: SamplePlaceSearchService.center,
            keyword: nil,
            filters: .init()
          )

          /// 초기 즐겨찾기 후보로 조회한 장소들이다.
          let places = try await sample.search(request).places.map(Self.sampleActivity)

          /// 최초에 저장할 예시 장소의 식별자다.
          let placeIDs = ["sample-cafe-1", "sample-walk-2", "sample-gallery-1"]
          for id in placeIDs {
            if let place = places.first(where: { $0.id == id }) {
              try store.save(place, recommendation: place.recommendation)
            }
          }
        }
        UserDefaults.standard.set(true, forKey: seededKey)
      } catch {
        // Favorites remains usable if the optional samples cannot be inserted.
      }
    }
  }

  /// 이전 조건을 채운 입력 화면과 제출 동작을 준비한다.
  ///
  /// - Parameter includedIDs: 저장한 곳에서 조건을 다시 입력할 때 유지할 범위다.
  /// - Returns: 복원할 입력 화면. 화면 생성기가 없으면 nil.
  private func makeConditions(includedIDs: [String]?) -> QuickSearchConditionsViewController? {
    self.screens?.conditions(criteria: self.criteria) { [weak self] criteria in
      self?.criteria = criteria
      self?.navigation.popToRootViewController(animated: false)
      self?.runSampleSearch(criteria, includedIDs: includedIDs)
    }
  }

  /// 지도에서 마지막 입력 조건을 다시 연다.
  ///
  /// - Parameter includedIDs: 저장한 곳만 다시 검색할 때의 장소 ID다.
  private func restoreConditions(includedIDs: [String]? = nil) {
    guard self.navigation.topViewController === self.browse else { return }

    if let sheet = self.resultSheet, self.browse.presentedViewController === sheet {
      guard
        !sheet.isBeingPresented,
        !sheet.isBeingDismissed,
        sheet.presentedViewController == nil
      else {
        return
      }

      sheet.dismiss(animated: true) { [weak self] in
        self?.restoreConditions(includedIDs: includedIDs)
      }
      return
    }
    guard let controller = self.makeConditions(includedIDs: includedIDs) else { return }

    self.navigation.pushViewController(controller, animated: true)
  }

  /// 샘플에만 누락된 활동 식별자와 유형을 부여한다.
  ///
  /// - Parameter place: 예시 장소다.
  /// - Returns: 기기 취향 계산을 검수할 수 있는 예시 장소다.
  nonisolated private static func sampleActivity(_ place: Place) -> Place {
    guard
      var activity = place.recommendation,
      activity.activityType == nil,
      let group = PlaceCategoryGroup(category: place.category)
    else {
      return place
    }

    activity.activityID = "preview-" + place.id
    switch group {
    case .cafe, .book: activity.activityType = "rest"
    case .food: activity.activityType = "food"
    case .walk: activity.activityType = "walk"
    case .gallery, .workshop: activity.activityType = "culture"
    }
    return Place(
      id: place.id,
      name: place.name,
      category: place.category,
      coordinate: place.coordinate,
      distanceMeters: place.distanceMeters,
      details: place.details,
      recommendation: activity
    )
  }

  /// 신규 요청을 구성하고 미리보기 전체 샘플에만 저장 범위를 적용한다.
  ///
  /// - Parameters:
  ///   - criteria: 이번에 제출한 조건이다.
  ///   - includedIDs: 저장한 곳에서 시작한 경우 전체 저장 장소 ID다.
  ///   - deadline: 전체 장소로 전환할 때 유지할 최초 마감이다.
  private func runSampleSearch(
    _ criteria: RecommendationCriteria,
    includedIDs: [String]? = nil,
    deadline: Date? = nil
  ) {
    guard
      let store = self.previewStore,
      let favorites = self.screens?.store as? CoreDataFavoritesStore,
      let seconds = criteria.time?.maximumSeconds
    else {
      return
    }

    /// 재검색에서 사용자가 처음 정한 마감을 연장하지 않는다.
    let end = deadline ?? Date().addingTimeInterval(Double(seconds))
    self.savedScope = includedIDs
    self.previewDeadline = end

    /// 검색이 끝날 때까지 표시하는 안내 창이다.
    let loading = UIAlertController(
      title: "추천을 불러오는 중이에요",
      message: nil,
      preferredStyle: .alert
    )

    self.browse.present(loading, animated: false)
    /// 입력 조건을 적용한 샘플 검색 서비스다.
    let service = SamplePlaceSearchService(criteria: criteria)
    Task { [weak self] in
      do {
        guard
          let request = try criteria.activityRequest(
            center: SamplePlaceSearchService.center,
            deadline: end,
            includedIDs: includedIDs,
            store: store,
            favorites: favorites
          )
        else {
          loading.dismiss(animated: false) { self?.showSearchMessage("추천 조건을 다시 확인해 주세요") }
          return
        }

        /// 샘플 서비스는 페이지 제한 없이 조건에 맞는 전체 후보를 반환한다.
        let response = try await service.search(request)

        /// 실제 서버에서는 후보 수를 제한하기 전에 포함 범위를 적용한다.
        let places = response.places.filter { includedIDs?.contains($0.id) ?? true }
        loading.dismiss(animated: false) {
          self?.showResults(places.map(Self.sampleActivity), savedOnly: includedIDs != nil)
        }
      } catch {
        loading.dismiss(animated: false) {
          self?.showSearchMessage("추천 결과를 불러오지 못했어요")
        }
      }
    }
  }

  /// 지도 마커를 갱신하고 추천 결과 시트를 표시한다.
  ///
  /// - Parameters:
  ///   - places: 검색 결과로 표시할 장소 목록이다.
  ///   - savedOnly: 저장 장소만 요청한 결과인지 나타낸다.
  private func showResults(_ places: [Place], savedOnly: Bool = false) {
    self.resultSheet = nil
    self.browse.show(places)
    guard
      !places.isEmpty
    else {
      self.showSearchMessage("조건에 맞는 장소가 없어요", savedOnly: savedOnly)
      return
    }

    /// 추천 결과 시트를 정의한 스토리보드다.
    let storyboard = UIStoryboard(name: "RecommendationResultsPreview", bundle: nil)

    /// 장소 선택과 즐겨찾기를 처리할 결과 목록 화면이다.
    let results = storyboard.instantiateViewController(identifier: "RecommendationResultsPreview")
      as RecommendationResultsPreviewViewController

    guard let screens = self.screens else { return }

    results.store = screens.store
    results.places = places
    results.onDismissPlace = { [weak self] place, remaining in
      self?.browse.show(remaining)
      if remaining.isEmpty {
        self?.resultSheet = nil
      }
      try self?.previewStore?.dismissRecommendation(place)
    }
    results.onSelectPlace = { [weak self, weak results] place in
      guard let self, let results, let sheet = self.resultSheet else { return }

      self.openRecommendation(place, candidates: results.places, from: sheet)
    }

    /// 지도 위에서 결과 목록을 표시할 시트다.
    let sheet = UINavigationController(rootViewController: results)
    sheet.additionalSafeAreaInsets.top = 18
    self.resultTransition.configure(sheet)
    self.resultTransition.onClose = { [weak sheet] in sheet?.dismiss(animated: true) }
    self.resultSheet = sheet
    self.browse.present(sheet, animated: true)
  }

  /// 결과 목록을 닫은 뒤에만 같은 지도에서 완료 화면을 연다.
  ///
  /// - Parameter id: 완료 버튼을 누른 활동의 실행 번호다.
  private func openReview(for id: UUID) {
    guard
      let sheet = self.resultSheet,
      self.browse.presentedViewController === sheet
    else {
      self.browse.showReview(for: id)
      return
    }
    guard
      !sheet.isBeingPresented,
      !sheet.isBeingDismissed,
      sheet.presentedViewController == nil
    else {
      return
    }

    sheet.dismiss(animated: true) { [weak self] in
      self?.browse.showReview(for: id)
    }
  }

  /// 지도에서 기존 결과 시트를 접거나 다시 연다.
  private func toggleResultSheet() {
    guard
      let sheet = self.resultSheet,
      self.navigation.topViewController === self.browse,
      self.selectedViewController === self.navigation
    else {
      return
    }

    if self.browse.presentedViewController === sheet {
      guard
        !sheet.isBeingPresented,
        !sheet.isBeingDismissed,
        sheet.presentedViewController == nil
      else {
        return
      }

      sheet.dismiss(animated: true)
    } else if self.browse.presentedViewController == nil {
      self.browse.present(sheet, animated: true)
    }
  }

  /// 검색 결과 안내와 조건 복귀 동작을 표시한다.
  ///
  /// - Parameters:
  ///   - title: 화면에 표시할 제목이다.
  ///   - savedOnly: 저장 장소 검색에서 전체 범위로 전환할 수 있는지 나타낸다.
  private func showSearchMessage(_ title: String, savedOnly: Bool = false) {
    /// 조건 입력으로 돌아가는 동작이 있는 안내 창이다.
    let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
    alert.addAction(
      UIAlertAction(title: "조건 다시 보기", style: .default) { [weak self] _ in
        self?.restoreConditions(includedIDs: self?.savedScope)
      }
    )
    if savedOnly {
      alert.addAction(UIAlertAction(title: "전체 장소에서 찾기", style: .default) { [weak self] _ in
        guard let self else { return }

        self.runSampleSearch(self.criteria, deadline: self.previewDeadline)
      })
    }
    self.browse.present(alert, animated: true)
  }

  /// 샘플 검색에서 선택한 추천 장소를 연다.
  ///
  /// - Parameters:
  ///   - place: 선택한 추천 장소다.
  ///   - candidates: 동일 검색에서 받은 전체 후보 목록이다.
  ///   - presenter: 뒤로 갈 때 복원할 목록이다.
  private func openRecommendation(
    _ place: Place,
    candidates: [Place],
    from presenter: UIViewController
  ) {
    guard let screens = self.screens, presenter.presentedViewController == nil else { return }

    /// 실제 서버와 독립적인 추천 상세 미리보기다.
    let controller = screens.recommendation(
      place: place,
      previewRouteOrigin: SamplePlaceSearchService.center
    )

    if let deadline = self.previewDeadline {
      /// 30분 조건에서 25분 활동을 검토할 여유를 둔 미리보기용 편도 시간이다.
      let walk = 180
      controller.viewModel?.context = .init(
        candidates: candidates,
        budget: self.criteria.budget?.maximum,
        hoursVerified: false,
        previewNote: "미리보기 예시 · 편도 도보 \(walk / 60)분 가정"
      ) { candidate, now in
        guard
          let stay = candidate.recommendation?.estimatedDurationSeconds
        else {
          return nil
        }

        /// 미리보기에서만 고정 도보 시간을 적용한 종료 예정 시각이다.
        let end = now.addingTimeInterval(Double(walk + stay))
        guard
          end <= deadline
        else {
          return nil
        }

        return ActivityExecution.Schedule(
          origin: SamplePlaceSearchService.center,
          isEstimated: true,
          departureAt: now,
          walkingSeconds: walk,
          activitySeconds: stay,
          earliestArrivalAt: nil,
          latestArrivalAt: deadline.addingTimeInterval(-Double(stay)),
          endAt: end,
          deadline: deadline
        )
      }
    }
    if let store = self.previewStore, let context = controller.viewModel?.context {
      controller.decisionCoordinator = ActivityDecisionCoordinator {
        [weak self] selected, now, plan in
        /// 미리보기에서만 사용할 활동이며 서버 활동 ID를 대신한다.
        let draft = ActivityExecution(
          executionID: UUID(),
          placeID: selected.id,
          activityID: "preview-" + selected.id,
          placeName: selected.name,
          activityName: selected.recommendation?.activityName ?? selected.name,
          activityType: selected.recommendation?.activityType ?? "preview",
          destination: selected.coordinate,
          estimatedCostKRWPerPerson: selected.recommendation?.estimatedCostKRWPerPerson,
          decidedAt: now,
          needsReconfirmation: false,
          schedule: plan,
          reminder: .init(
            requestID: UUID(),
            identifier: "",
            mode: "end",
            fireAt: plan.endAt
          )
        )

        return try ActivityDecisionViewModel(
          draft: draft,
          services: .init(
            store: store,
            cancel: { _ in },
            schedule: { _ in "scheduled" },
            didChange: { [weak self] in self?.browse.activeID = $0.executionID }
          ),
          isPreview: true,
          canStart: { context.schedule(selected, $0) != nil }
        )
      }
    }
    controller.onPreviewWalkingRoute = { [weak controller] destination in
      controller?.showRoutusMessage(
        "길찾기",
        message: "\(destination.name)의 도보 안내는 지도 통합 시 제공돼요."
      )
    }
    controller.modalPresentationStyle = .fullScreen
    presenter.present(controller, animated: true)
  }
}
