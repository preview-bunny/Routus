import UIKit
import UserNotifications

/// 일반·추천 상세에서 같은 장소를 선택해 공유와 길찾기, 복귀를 대조한다.
extension IntegrationChecks {
  /// 글자를 최대로 키워도 지도 버튼의 터치 영역과 심벌 표시 공간이 유지되는지 확인한다.
  ///
  /// - Parameters:
  ///   - screen: 스토리보드에서 표시한 홈 또는 길찾기 화면이다.
  ///   - keys: 검사할 버튼의 아웃렛 이름이다.
  private func checkMapIcons(on screen: UIViewController, keys: [String]) {
    defer {
      screen.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
      screen.view.layoutIfNeeded()
    }
    for size in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
      screen.traitOverrides.preferredContentSizeCategory = size
      screen.view.layoutIfNeeded()
      for key in keys {
        /// 실제 화면의 고정 크기 버튼이다.
        let button = screen.value(forKey: key) as! UIButton
        button.layoutIfNeeded()
        guard
          let icon = button.imageView,
          let image = icon.image
        else {
          self.record(false, "\(key) 아이콘 누락")
          continue
        }

        /// 아이콘이 잘리는지 버튼 내부 좌표로 검사한다.
        let frame = icon.convert(icon.bounds, to: button)
        self.record(
          button.bounds.width >= 44 && button.bounds.height >= 44
            && button.bounds.contains(frame) && frame.width + 1 >= image.size.width
            && frame.height + 1 >= image.size.height,
          "\(type(of: screen)) \(key) \(size.rawValue) 아이콘 \(frame.size) 원본 \(image.size)"
        )
      }
    }
  }

  /// 실제 저장소를 임시 기기에 만들고 두 상세 화면을 차례대로 검사한다.
  ///
  /// - Throws: 저장소나 화면 전환이 실패하면 검사를 중단한다.
  func run() async throws {
    /// 테스트 기기 외부의 즐겨찾기는 사용하지 않는다.
    let store = try CoreDataFavoritesStore()
    /// 일반 검색에서 선택한 장소다.
    let place = self.place(recommended: false)

    /// 지도 링크에 정확한 좌표를 포함한다.
    let share = PlaceShareContent(
      name: place.name,
      address: place.details?.address,
      coordinate: place.coordinate
    )

    self.record(
      share.text == "온기 전시실\n성수동\nhttps://map.kakao.com/link/map/37.54,127.05",
      "장소명·주소·위도·경도 순서"
    )
    /// 주소와 좌표가 없을 때 잘못된 지도 링크를 만들지 않는다.
    let missing = PlaceShareContent(name: place.name, address: "  ", coordinate: nil)
    self.record(missing.text == place.name, "미확인 위치 생략")

    #if DEBUG
    try await self.checkReminderMenu()
    #endif
    try await self.checkPlace(place, store: store)

    try await self.checkReopeningDirections(place)

    try await self.checkPreview(place, closeEarly: false)

    try await self.checkPreview(place, closeEarly: true)

    try await self.checkInterruptedPreview(place)

    try await self.checkModeLoading(place)

    try await self.checkSavedPlace(place, store: store)

    try await self.checkRecommendation(self.place(recommended: true), store: store)

    try await self.checkDecision(self.place(recommended: true, price: 9_000), store: store)
  }

  #if DEBUG
  /// 실제 알림 권한 요청 없이 개발 메뉴의 진입과 예약 상태 표시를 확인한다.
  ///
  /// - Throws: 화면 전환이나 기기 조회가 제한 시간을 초과하면 실패한다.
  private func checkReminderMenu() async throws {
    self.write("마이페이지 · 테스트 메뉴 진입")

    /// 실제 마이페이지의 설정 목록을 사용한다.
    let page: MyPageViewController = UIStoryboard(name: "MyPage", bundle: nil)
      .instantiateViewController(identifier: "MyPageViewController")

    self.navigation.pushViewController(page, animated: false)
    try await self.wait { page.viewIfLoaded?.window != nil }
    self.write("마이페이지 · 테스트 버튼 확인")
    /// 개발 빌드에 추가된 버튼을 찾는다.
    let stack = page.value(forKey: "menuStack") as! UIStackView
    guard
      let button = stack.arrangedSubviews.last as? UIButton,
      button.accessibilityIdentifier == "debug.reminder"
    else {
      self.record(false, "개발용 알림 테스트 버튼")
      return
    }

    button.sendActions(for: .touchUpInside)
    self.write("마이페이지 · 알림 메뉴 표시 대기")
    try await self.wait { page.presentedViewController is UIAlertController }
    /// 기기 알림 센터에서 읽은 상태와 테스트 선택지다.
    let menu = page.presentedViewController as! UIAlertController
    self.write("마이페이지 · 알림 권한 조회 대기")
    for _ in 0..<100 {
      if let message = menu.message, message.contains("알림 권한"),
        message.contains("대기 중인 예약 없음") {
        break
      }

      try await Task.sleep(for: .milliseconds(200))
    }
    self.write(menu.message ?? "알림 메뉴 설명 없음")
    self.record(menu.message?.contains("대기 중인 예약 없음") == true, "빈 테스트 예약 목록")
    self.record(menu.message?.contains("알림 권한") == true, "개발용 알림 권한 상태 조회")
    self.record(
      menu.actions.prefix(3).allSatisfy { !$0.isEnabled },
      "원본과 테스트 예약이 확인되지 않으면 복사와 취소 비활성화"
    )
    if menu.message?.contains("응답 지연") == true {
      self.record(
        menu.actions.contains { $0.title == "다시 조회" && $0.isEnabled },
        "조회 지연 시 재시도 제공"
      )
    } else {
      self.record(menu.message?.contains("먼저 예약") == true, "원본 예약 방법 안내")
    }
    self.record(
      menu.actions.prefix(5).compactMap(\.title) == [
        "10초 후 알림", "30초 후 알림", "테스트 예약 취소", "알림 설정 열기", "닫기"
      ],
      "개발용 알림 메뉴 연결"
    )
    try await self.wait { !menu.isBeingPresented }
    page.dismiss(animated: false)
    try await self.wait { page.presentedViewController == nil }
    self.navigation.popViewController(animated: false)
  }
  #endif

  /// 소개글 펼침과 사진 재시도를 검증할 장소를 만든다.
  ///
  /// - Parameters:
  ///   - recommended: 추천 활동이 포함되면 참이다.
  ///   - price: 장소와 추천 활동의 1인 비용(원)이다.
  /// - Returns: 실제 사용자 정보가 없는 테스트 장소다.
  private func place(recommended: Bool, price: Int = 0) -> Place {
    return Place(
      id: "test-place",
      name: "온기 전시실",
      category: "전시장",
      coordinate: Coordinate(latitude: 37.54, longitude: 127.05),
      distanceMeters: 345,
      details: PlaceDetails(
        address: "성수동",
        summary: String(repeating: "전시장 내부에서 그림을 감상해요. ", count: 20),
        imageURL: recommended ? nil : URL(string: "https://example.invalid/photo"),
        rating: nil,
        reviewCount: nil,
        openingHoursText: nil,
        priceKRWPerPerson: price
      ),
      recommendation: recommended ? Recommendation(
        activityID: "test-art",
        activityType: "art",
        activityName: "그림 감상",
        reason: "실내 전시",
        walkingDurationSeconds: 300,
        estimatedDurationSeconds: 1800,
        totalDurationSeconds: 2100,
        estimatedCostKRWPerPerson: price,
        hoursVerified: false,
        latestArrivalAt: Date().addingTimeInterval(1200)
      ) : nil
    )
  }

  /// 추천 상세에서 실제 버튼으로 설정 화면을 열고 취소와 저장을 분리한다.
  ///
  /// - Parameters:
  ///   - place: 예상 도보 5분인 추천 장소다.
  ///   - store: 시뮬레이터의 즐겨찾기 저장소다.
  /// - Throws: 화면 전환 제한 시간이나 저장 오류를 전달한다.
  private func checkDecision(_ place: Place, store: CoreDataFavoritesStore) async throws {
    /// 알림 끄기를 선택하므로 시스템 권한 요청은 발생하지 않는다.
    let model = ActivityNavigationModel(
      store: try FileActivityStore.shared.get(),
      notifications: LocalActivityNotificationService()
    )

    /// 실제 추천 상세와 알림 설정 스토리보드를 연결한다.
    let screen: RecommendationDetailViewController = UIStoryboard(
      name: "RecommendationDetail",
      bundle: nil
    )
      .instantiateViewController(identifier: "RecommendationDetail")

    /// 미니 지도 준비 후 길찾기 지도를 준비하는 실제 순서를 재현한다.
    let miniMap = DetailMap()
    screen.makeMapDisplay = { miniMap }
    screen.viewModel = RecommendationDetailViewModel(place: place, store: store)

    /// 같은 탐색에서 선택 가능한 무료 대안이다.
    let free = Place(
      id: "free",
      name: "온기 정원길",
      category: "공원",
      coordinate: place.coordinate,
      distanceMeters: 100,
      details: nil,
      recommendation: Recommendation(
        activityName: "산책",
        reason: nil,
        estimatedDurationSeconds: 1800,
        estimatedCostKRWPerPerson: 0
      )
    )

    screen.viewModel?.context = .init(
      candidates: [place, free],
      budget: nil,
      hoursVerified: false
    ) {
      item, date in
      .init(
        origin: item.coordinate,
        isEstimated: true,
        departureAt: date,
        walkingSeconds: 300,
        activitySeconds: 1800,
        earliestArrivalAt: nil,
        latestArrivalAt: date.addingTimeInterval(1200),
        endAt: date.addingTimeInterval(2100),
        deadline: date.addingTimeInterval(3600)
      )
    }
    screen.activityValidator = .init(
      locationService: DecisionLocation(),
      walkingService: DecisionRoute()
    )
    screen.decisionCoordinator = ActivityDecisionCoordinator { item, date, plan in
      try model.decision(place: item, at: date, schedule: plan)
    }
    /// 취소와 저장을 구분해 지도 복귀 횟수를 확인한다.
    var returnsToMap = 0
    screen.decisionCoordinator?.onSaved = { returnsToMap += 1 }

    /// 활동 결정과 별도로 길찾기 조회만 보류한다.
    let walking = PendingPreviewService()
    defer { walking.canRespond = true }
    /// 추천 시 사용한 기준점과 다른 실제 출발지다.
    let location = DecisionLocation()

    /// 추천 상세의 실제 길찾기 전환을 담당한다.
    let coordinator = MainMapCoordinator(
      navigationController: self.navigation,
      dependencies: AppDependencies(
        walkingRouteService: walking,
        locationService: location,
        mapDisplayFactory: { DetailMap() }
      )
    )

    screen.walkingCoordinator = coordinator
    screen.originService = location
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { miniMap.active }
    miniMap.delegate?.mapDisplayDidBecomeReady(miniMap)
    try await self.wait { screen.preparedWalkingMap != nil }
    try await self.checkRecommendationDirections(
      screen,
      service: walking,
      coordinator: coordinator
    )
    /// 무료 대안이 있어도 상세에 별도의 절감 버튼을 다시 만들지 않는다.
    ///
    /// - Parameter view: 현재 검사할 뷰다.
    /// - Returns: 하위 뷰에 절감 제안 버튼이 있으면 참이다.
    func hasSavingsButton(in view: UIView) -> Bool {
      if let button = view as? UIButton,
        button.configuration?.title?.contains("절약") == true {
        return true
      }
      return view.subviews.contains { hasSavingsButton(in: $0) }
    }
    self.record(!hasSavingsButton(in: screen.view), "무료 후보가 있어도 절감 버튼 생략")
    /// 활동이 있는 추천에서만 보여야 하는 버튼이다.
    let button = screen.value(forKey: "decisionButton") as! UIButton
    self.record(!button.isHidden && button.isEnabled, "활동 결정 버튼 노출")
    for save in [false, true] {
      button.sendActions(for: .touchUpInside)
      try await self.wait {
        screen.presentedViewController is ActivityDecisionViewController
          && screen.presentedViewController?.isBeingPresented == false
      }
      /// 실제 화면 전환으로 생성된 알림 시트다.
      let sheet = screen.presentedViewController as! ActivityDecisionViewController
      self.record(sheet.viewModel?.draft.schedule.walkingSeconds == 420, "실제 경로 7분 반영")
      if save {
        /// 권한 요청 없이 저장할 수 있는 끄기 선택지다.
        let choices = sheet.value(forKey: "buttons") as! [UIButton]
        choices.first { $0.tag == ReminderChoice.allCases.firstIndex(of: .off) }?
          .sendActions(for: .touchUpInside)
      }
      /// 첫 진입에서는 취소하고 다음 진입에서는 저장한다.
      let action = sheet.value(forKey: save ? "saveButton" : "cancelButton") as! UIButton
      /// 저장 전에 지도 복귀와 길찾기 방법을 안내한다.
      let notice = sheet.value(forKey: "noticeLabel") as! UILabel
      self.record(notice.text?.contains("진행 카드") == true, "저장 후 길찾기 안내")
      action.sendActions(for: .touchUpInside)
      try await self.wait { screen.presentedViewController == nil }
      self.record(returnsToMap == (save ? 1 : 0), "저장 성공 시에만 한 번 지도 복귀")
      self.record(
        model.store.activeExecution()?.reminder.status == (save ? "off" : nil),
        save ? "알림 끄기로 저장" : "결정 취소 시 미저장"
      )
      self.record(
        self.bannerMessages() == (save ? ["활동을 시작했어요"] : []),
        "활동 결정 저장 성공 시에만 한 번 안내"
      )
    }
    self.close(screen)
    try await self.wait { screen.viewIfLoaded?.window == nil }

    try await self.checkProgressCard(place: place)
  }

  /// 저장된 활동이 지도와 도보 안내 전환에서 유지되는지 확인한다.
  ///
  /// - Parameter place: 저장한 활동 장소다.
  /// - Throws: 지도 연결 또는 알림 복원 오류를 전달한다.
  private func checkProgressCard(place: Place) async throws {
    /// 홈 화면과 동일한 스토리보드를 사용한다.
    let map: MainMapViewController = UIStoryboard(name: "MainMap", bundle: nil)
      .instantiateViewController(identifier: "MainMapViewController")

    /// 지도 SDK와 위치 센서를 사용하지 않는 홈 환경이다.
    let coordinator = MainMapCoordinator(
      navigationController: self.navigation,
      dependencies: AppDependencies(
        walkingRouteService: DecisionRoute(),
        locationService: DecisionLocation(),
        mapDisplayFactory: { DetailMap() }
      )
    )

    coordinator.start(with: map)
    self.navigation.setViewControllers([map], animated: false)
    try await self.wait { map.viewIfLoaded?.window != nil }
    self.checkMapIcons(on: map, keys: ["locateButton", "zoomInButton", "zoomOutButton"])
    /// 기존 지도에 실패를 두 번 전달해도 안내와 재시도는 하나만 남아야 한다.
    let display = map.mapDisplay as! DetailMap
    /// 지도에 표시된 오류 안내를 확인할 영역이다.
    let host = map.value(forKey: "mapContainerView") as! UIView
    /// 오류를 전달하기 전의 연결 횟수다.
    let initialCount = display.attachments
    map.mapDisplay(display, didFailWith: "지도 준비 실패")
    map.mapDisplay(display, didFailWith: "다시 연결해 주세요.")
    /// 재시도 버튼은 연속 입력에도 연결을 한 번만 시작한다.
    let prompts = host.subviews.filter { $0.accessibilityIdentifier == "map.retry" }
    self.record(prompts.count == 1, "지도 중복 오류 안내 한 건")
    if let retry = prompts.first as? UIButton {
      retry.sendActions(for: .touchUpInside)
      retry.sendActions(for: .touchUpInside)
    }
    self.record(display.attachments == initialCount + 1, "같은 지도에 재시도 한 번")
    map.mapDisplay(display, didFailWith: "다시 연결해 주세요.")
    map.mapDisplayDidBecomeReady(display)
    map.mapDisplay(DetailMap(), didFailWith: "이전 지도")
    self.record(
      !host.subviews.contains { $0.accessibilityIdentifier == "map.retry" },
      "지도 준비 후 안내 제거와 이전 지도 오류 무시"
    )
    guard
      let active = coordinator.activities?.model.store.activeExecution(),
      let app = UIApplication.shared.delegate as? AppDelegate
    else {
      self.record(false, "저장한 활동 복원")
      return
    }

    /// 진행 카드는 조작 가능한 크기와 접근성 설명을 제공한다.
    let card = map.value(forKey: "activityCard") as! UIButton
    for style in [UIUserInterfaceStyle.light, .dark] {
      map.overrideUserInterfaceStyle = style
      map.view.layoutIfNeeded()
      self.record(
        self.tappable(card, in: map.view) && card.accessibilityLabel?.contains("알림 꺼짐") == true,
        "진행 카드 터치 및 알림 상태 읽기 · " + (style == .dark ? "다크" : "라이트")
      )
    }
    app.pendingActivityID = UUID()
    coordinator.openPendingActivity()
    self.record(app.pendingActivityID == nil && map.presentedViewController == nil, "이전 알림 무시")

    /// 진행 화면의 경로는 새로 요청하지 않고 같은 미리보기를 사용한다.
    let route = try await DecisionRoute().route(
      from: active.schedule.origin,
      to: place.coordinate
    )

    map.viewModel.beginWalkingRoute(
      origin: active.schedule.origin,
      destination: place,
      preview: route
    )
    self.record(card.isHidden, "도보 안내 중 진행 카드 숨김")
    /// 같은 알림이 장면과 알림 센터에서 전달되는 상황을 재현한다.
    let content = UNMutableNotificationContent()
    content.userInfo = [ActivityReminder.executionIDKey: active.executionID.uuidString]
    /// 개발용 요청은 실행 정보가 섞여 있어도 열지 않는다.
    let debug = UNNotificationRequest(identifier: "debug", content: content, trigger: nil)
    /// 동일 알림을 구분하는 실제 전달 시각이다.
    let delivered = Date()
    app.receiveActivityTap(request: debug, deliveredAt: delivered)
    self.record(app.pendingActivityID == nil, "활동 식별자가 다른 알림 무시")

    /// 실제 활동 요청 형식으로 지도 연결 전에 들어온 응답을 검증한다.
    let request = UNNotificationRequest(
      identifier: ActivityReminder.identifier(for: active.executionID),
      content: content,
      trigger: nil
    )

    app.receiveActivityTap(request: request, deliveredAt: delivered)
    self.record(
      app.pendingActivityID == active.executionID && map.presentedViewController == nil,
      "경로 안내 중 알림 진입 보류"
    )
    map.viewModel.endWalkingRoute()
    self.record(
      !card.isHidden && coordinator.activities?.model.store.activeExecution() == active,
      "안내 종료 후 활동과 알림 유지"
    )
    coordinator.openPendingActivity(at: active.schedule.endAt.addingTimeInterval(-1))
    self.record(map.presentedViewController is UIAlertController, "종료 1초 전 진행 메뉴 진입")
    app.receiveActivityTap(request: request, deliveredAt: delivered)
    self.record(app.pendingActivityID == nil, "같은 알림 중복 진입 차단")
    try await self.wait { map.presentedViewController?.isBeingPresented == false }
    map.dismiss(animated: false)
    try await self.wait { map.presentedViewController == nil }
    app.pendingActivityID = active.executionID
    coordinator.openPendingActivity(at: active.schedule.endAt)
    self.record(
      map.presentedViewController is ActivityReviewViewController
        && coordinator.activities?.model.store.activeExecution() == active,
      "종료 정각에는 자동 완료 없이 확인 화면만 열기"
    )
    try await self.wait { map.presentedViewController?.isBeingPresented == false }
    guard
      let review = map.presentedViewController as? ActivityReviewViewController
    else {
      self.record(false, "활동 완료 시트 열기")
      return
    }

    try await self.checkReview(review)

    self.record(self.bannerMessages() == ["내 활동 기록에 저장했어요"], "활동 완료 후 저장 안내")
    /// 실제 활동 기록과 카드 해제를 함께 확인한다.
    let completion = coordinator.activities?.model.store.records().first?.completion
    self.record(
      card.isHidden && completion?.actualMinutes == 37 && completion?.actualCostKRW == 0
        && completion?.rating == .good,
      "직접 수정한 시간과 무료 지출 저장 후 진행 카드 해제"
    )

    app.pendingActivityID = active.executionID
    coordinator.openPendingActivity()
    self.record(app.pendingActivityID == nil && map.presentedViewController == nil, "완료한 알림 무시")

    try await self.checkDelayedCancellation(active, on: map)
  }

  /// 기기 알림 취소를 기다리지 않고 저장을 마치며 연속 입력은 한 번만 반영한다.
  ///
  /// - Parameters:
  ///   - active: 별도 저장소에서 완료할 활동이다.
  ///   - map: 실제 완료 화면을 띄울 지도다.
  /// - Throws: 저장소 준비나 화면 전환에 실패하면 검사 오류를 전달한다.
  private func checkDelayedCancellation(
    _ active: ActivityExecution,
    on map: MainMapViewController
  ) async throws {
    /// 기존 기록과 분리해 저장 횟수를 확인할 파일이다.
    let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    /// 임시 폴더 안에서만 저장 경로를 바꿔 쓰기 실패를 재현한다.
    let storage = folder.appendingPathComponent("activity")
    /// 완료 입력과 재시도에서 같은 파일을 사용한다.
    let url = storage.appendingPathComponent("records.json")

    defer {
      // 임시 파일 삭제 실패는 활동 완료 검사 결과에 영향을 주지 않는다.
      // 임시 파일 정리 실패가 검사 결과를 덮어쓰지 않게 한다.
      try? FileManager.default.removeItem(at: folder)
    }

    /// 완료 전 활동을 한 건만 등록한 저장소다.
    let store = try FileActivityStore(fileURL: url)
    try store.replace(active, replacing: nil)

    /// 실제 기기 응답에 의존하지 않고 취소를 보류한다.
    let notifications = DelayedReminderCancellation()
    defer { notifications.resume() }

    /// 앱과 같은 저장 및 알림 정리 동작을 연결한다.
    let coordinator = ActivityNavigationCoordinator(
      map: map,
      model: ActivityNavigationModel(store: store, notifications: notifications)
    )

    coordinator.showReview(active)

    try await self.wait { map.presentedViewController?.isBeingPresented == false }

    guard
      let review = map.presentedViewController as? ActivityReviewViewController
    else {
      self.record(false, "알림 취소 지연 검사 화면 열기")
      return
    }

    try await self.checkRetryInputs(review, storage: storage)

    self.record(
      store.activeExecution() == active && store.records().isEmpty
        && notifications.cancelledIDs.isEmpty,
      "저장 실패 시 기존 활동과 예약 유지"
    )

    /// 첫 입력을 처리하는 동안 두 번째 요청을 차단해야 한다.
    let save = review.value(forKey: "saveButton") as! UIButton
    save.sendActions(for: .touchUpInside)
    save.sendActions(for: .touchUpInside)

    try await self.wait {
      map.presentedViewController == nil && !notifications.cancelledIDs.isEmpty
    }

    /// 재시도로 저장한 최종 평가와 금액을 다시 읽는다.
    let completion = store.records().first?.completion

    self.record(
      completion?.rating == .normal && completion?.actualMinutes == 180
        && completion?.actualCostKRW == 12_500,
      "재입력 없이 다시 저장한 시간·평가·지출 일치"
    )
    self.record(
      store.activeExecution() == nil && store.records().count == 1
        && notifications.cancelledIDs == [active.executionID],
      "알림 취소 응답 전 화면 닫기와 중복 저장·취소 방지"
    )
  }

  /// 다크 모드와 큰 글씨에서 입력을 변경하고 쓰기 실패 후 같은 값으로 재시도한다.
  ///
  /// - Parameters:
  ///   - screen: 실제 완료 입력 화면이다.
  ///   - storage: 이 검사에서만 사용하는 임시 저장 폴더다.
  /// - Throws: 임시 폴더를 옮기지 못하거나 오류 안내가 나타나지 않으면 실패한다.
  private func checkRetryInputs(
    _ screen: ActivityReviewViewController,
    storage: URL
  ) async throws {
    screen.overrideUserInterfaceStyle = .dark
    screen.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
    screen.view.layoutIfNeeded()

    /// 직접 입력한 시간과 증감 버튼이다.
    let minutes = screen.value(forKey: "minutesField") as! UITextField
    /// 하한에서 비활성화되는 버튼이다.
    let less = screen.value(forKey: "lessButton") as! UIButton
    /// 상한에서 비활성화되는 버튼이다.
    let more = screen.value(forKey: "moreButton") as! UIButton
    /// 잘못된 입력에서는 비활성화되어야 한다.
    let save = screen.value(forKey: "saveButton") as! UIButton
    /// 빠른 시간 선택 표시를 확인할 버튼이다.
    let choices = screen.value(forKey: "durationStack") as! UIStackView

    minutes.text = "+30"
    minutes.sendActions(for: .editingChanged)
    self.record(
      !less.isEnabled && !more.isEnabled && !save.isEnabled
        && choices.arrangedSubviews.allSatisfy { !$0.accessibilityTraits.contains(.selected) },
      "부호가 있는 시간의 빠른 선택과 조절 차단"
    )

    minutes.text = " 3 "
    minutes.sendActions(for: .editingChanged)
    less.sendActions(for: .touchUpInside)
    self.record(minutes.text == "1" && !less.isEnabled, "공백 포함 시간 조절과 1분 하한")

    minutes.text = " 179 "
    minutes.sendActions(for: .editingChanged)
    more.sendActions(for: .touchUpInside)
    self.record(minutes.text == "180" && !more.isEnabled, "공백 포함 시간 조절과 180분 상한")

    /// 큰 글씨로 바뀌어도 평가와 지출 선택에 모두 접근할 수 있어야 한다.
    let ratings = screen.value(forKey: "ratingStack") as! UIStackView
    /// 처음 고른 평가다.
    let good = screen.value(forKey: "goodButton") as! UIButton
    /// 저장 전에 바꾼 평가다.
    let normal = screen.value(forKey: "normalButton") as! UIButton
    /// 금액을 붙여 넣는 입력란이다.
    let cost = screen.value(forKey: "costField") as! UITextField
    /// 기존 원 단위 잔액에 더할 금액 버튼 모음이다.
    let amounts = screen.value(forKey: "amountStack") as! UIStackView

    good.sendActions(for: .touchUpInside)
    normal.sendActions(for: .touchUpInside)
    cost.text = " 2,500 "
    cost.sendActions(for: .editingChanged)
    (amounts.viewWithTag(10_000) as! UIButton).sendActions(for: .touchUpInside)
    screen.view.layoutIfNeeded()
    self.record(
      screen.traitCollection.userInterfaceStyle == .dark && ratings.axis == .vertical
        && amounts.axis == .vertical && !good.accessibilityTraits.contains(.selected)
        && normal.accessibilityTraits.contains(.selected) && cost.text == "12,500"
        && self.tappable(save, in: screen.view),
      "다크 모드·큰 글씨에서 평가 변경과 공백 포함 지출 누적"
    )

    /// 쓰기 실패 후 동일한 폴더를 복원해 실제 저장 버튼으로 재시도한다.
    let backup = storage.appendingPathExtension("backup")

    try FileManager.default.moveItem(at: storage, to: backup)
    save.sendActions(for: .touchUpInside)

    try await self.wait { screen.presentedViewController?.isBeingPresented == false }

    self.record(
      (screen.presentedViewController as? UIAlertController)?.title == "저장하지 못했어요. 다시 시도해 주세요.",
      "저장 실패 시 재시도 안내"
    )
    screen.dismiss(animated: false)

    try await self.wait { screen.presentedViewController == nil }
    try FileManager.default.moveItem(at: backup, to: storage)

    self.record(
      minutes.text == "180" && normal.accessibilityTraits.contains(.selected)
        && cost.text == "12,500" && save.isEnabled && screen.view.isUserInteractionEnabled,
      "실패 후 시간·평가·지출과 저장 버튼 유지"
    )
  }

  /// 완료 화면에서 빠른 선택과 직접 입력, 평가와 선택 지출을 확인한다.
  ///
  /// - Parameter screen: 진행 카드와 연결된 완료 화면이다.
  /// - Throws: 저장 후 시트가 닫히지 않으면 검사 오류를 전달한다.
  private func checkReview(_ screen: ActivityReviewViewController) async throws {
    /// 미리 선택하지 않는 실제 활동 시간이다.
    let minutes = screen.value(forKey: "minutesField") as! UITextField
    /// 빈 값도 허용하는 지출이다.
    let cost = screen.value(forKey: "costField") as! UITextField
    /// 자주 사용하는 분 단위 시간 목록이다.
    let choices = screen.value(forKey: "durationStack") as! UIStackView
    /// 직접 입력으로 변경하기 전에 선택할 시간이다.
    let halfHour = choices.viewWithTag(30) as! UIButton
    /// 사용자가 직접 선택할 평가다.
    let good = screen.value(forKey: "goodButton") as! UIButton
    /// 필수 값이 모두 입력된 경우에만 동작한다.
    let save = screen.value(forKey: "saveButton") as! UIButton
    self.record(!save.isEnabled && minutes.text == "" && cost.text == "", "실제 값 자동 입력 방지")
    self.record(choices.arrangedSubviews.map(\.tag) == [20, 30, 40], "예상 30분 앞뒤 선택지")
    halfHour.sendActions(for: .touchUpInside)
    self.record(minutes.text == "30" && !save.isEnabled, "30분 선택 후 평가 대기")
    good.sendActions(for: .touchUpInside)
    self.record(
      [halfHour, good].allSatisfy { button in
        button.configuration?.image == nil && button.contentHorizontalAlignment == .center
          && button.configuration?.titleAlignment == .center
          && button.accessibilityTraits.contains(.selected)
      },
      "시간과 평가 선택 시 체크 없이 제목 중앙 정렬과 선택 상태 유지"
    )
    self.record(
      minutes.inputAccessoryView == nil && cost.inputAccessoryView == nil,
      "시간과 지출 입력에 별도 완료 버튼 미표시"
    )
    /// 알림을 끈 활동에는 저장 위치만 안내한다.
    let hint = screen.value(forKey: "hintLabel") as! UILabel
    self.record(hint.text?.contains("마이페이지") == true, "종료 알림이 없을 때 저장 위치 안내")
    self.record(save.isEnabled && good.accessibilityTraits.contains(.selected), "지출 생략 가능")
    /// 5분씩 조절한 뒤 원래 선택으로 복귀한다.
    let more = screen.value(forKey: "moreButton") as! UIButton
    /// 선택한 시간에서 5분을 뺀다.
    let less = screen.value(forKey: "lessButton") as! UIButton
    more.sendActions(for: .touchUpInside)
    self.record(minutes.text == "35", "5분 늘리기")
    less.sendActions(for: .touchUpInside)
    self.record(minutes.text == "30", "5분 줄이기")
    /// 빠른 입력은 기존 직접 입력에 원 단위로 더한다.
    let amounts = screen.value(forKey: "amountStack") as! UIStackView
    /// 직접 읽을 수 있는 만·천 단위 표기다.
    let help = screen.value(forKey: "costHelp") as! UILabel
    cost.text = "1500"
    cost.sendActions(for: .editingChanged)
    for amount in [10_000, 1_000] {
      /// 더할 금액에 맞는 버튼이다.
      let button = amounts.viewWithTag(amount) as! UIButton
      button.sendActions(for: .touchUpInside)
    }
    self.record(
      cost.text == "12,500" && help.text == "1만 2천 500원" && save.isEnabled,
      "직접 입력과 천·만 단위 합산"
    )
    screen.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
    screen.view.layoutIfNeeded()
    self.record(choices.axis == .vertical, "큰 글씨에서 시간 버튼 세로 정렬")
    screen.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
    minutes.text = "181"
    minutes.sendActions(for: .editingChanged)
    self.record(!save.isEnabled && !halfHour.accessibilityTraits.contains(.selected), "시간 초과 차단")
    minutes.text = "37"
    minutes.sendActions(for: .editingChanged)
    cost.text = "-1"
    cost.sendActions(for: .editingChanged)
    self.record(!save.isEnabled, "음수 지출 저장 방지")
    /// 미입력과 무료를 구분한다.
    let clear = screen.value(forKey: "clearCostButton") as! UIButton
    clear.sendActions(for: .touchUpInside)
    self.record(cost.text == "" && save.isEnabled, "지출 지우기")
    /// 0원 기록은 사용자가 직접 무료를 선택한다.
    let free = amounts.arrangedSubviews[0] as! UIButton
    free.sendActions(for: .touchUpInside)
    self.record(cost.text == "0" && free.accessibilityTraits.contains(.selected), "무료 선택")
    screen.view.layoutIfNeeded()
    self.record(self.tappable(save, in: screen.view), "무료 활동 저장 가능")
    save.sendActions(for: .touchUpInside)
    try await self.wait { screen.presentingViewController == nil }
  }

  /// 일반 상세에서 지도와 사진을 동시에 재시도한 뒤 닫는다.
  ///
  /// - Parameters:
  ///   - place: 검색 결과의 원본 장소다.
  ///   - store: 일반·추천 상세에 연결할 저장소다.
  /// - Throws: 요청이나 화면이 제한 시간 내에 준비되지 않으면 실패한다.
  private func checkPlace(_ place: Place, store: CoreDataFavoritesStore) async throws {
    /// 메인 지도에서 여는 실제 스토리보드다.
    let screen = UIStoryboard(name: "PlaceDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "PlaceDetail") as! PlaceDetailViewController

    /// 지도 교체와 늦게 도착한 이벤트를 확인할 대역 목록이다.
    var maps: [DetailMap] = []
    screen.makeMapDisplay = {
      /// 새로 연결하는 일반 상세 지도다.
      let display = DetailMap()
      maps.append(display)
      return display
    }
    /// 길찾기 버튼이 전달한 장소다.
    var destination: Place?
    screen.configure(
      with: place,
      onToggleFavorite: { try store.toggleFavorite($0) },
      onStartWalkingRoute: { destination = $0 }
    )
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { screen.viewIfLoaded?.window != nil }
    /// 지도 재시도 버튼이다.
    let map = screen.value(forKey: "mapRetryButton") as! UIButton
    /// 사진 상태 표시를 담당하는 버튼이다.
    let photo = screen.value(forKeyPath: "heroImageView.statusButton") as! UIButton
    /// 기존 상세 전용 핀과 지도 배경을 확인한다.
    let pin = screen.value(forKey: "mapPin") as! UIImageView
    /// 사용자 조작을 받지 않는 지도 영역이다.
    let host = screen.value(forKey: "mapHostView") as! UIView
    try await self.wait { maps.first?.active == true }
    self.record(maps[0].camera?.center == place.coordinate, "일반 상세 장소 좌표 우선")
    self.record(pin.isHidden && !host.isUserInteractionEnabled, "지도 준비 전 핀 숨김과 조작 차단")
    maps[0].delegate?.mapDisplay(maps[0], didFailWith: "offline")
    self.write("일반 상세 · 사진과 지도 오류 대기")
    try await self.wait { !map.isHidden && photo.configuration?.title == "사진 다시 불러오기" }

    try await self.checkControls(screen, store: store, place: place)

    self.record(destination == place, "일반 상세의 길찾기 목적지 일치")

    DetailProtocol.stopped.removeAll()
    for button in [map, photo] {
      button.sendActions(for: .touchUpInside)
      button.sendActions(for: .touchUpInside)
    }
    try await self.wait { maps.count >= 2 && maps[1].active }
    self.record(maps.count == 2 && !maps[0].active && maps[0].delegate == nil, "지도 한 번만 교체")
    screen.mapDisplayDidBecomeReady(maps[0])
    self.record(pin.isHidden, "이전 지도 준비 이벤트 무시")
    maps[1].delegate?.mapDisplayDidBecomeReady(maps[1])
    self.record(!pin.isHidden && pin.image != nil && !host.isHidden, "지도와 기존 상세 핀 표시")
    self.record(maps[1].content.markers.isEmpty, "SDK 마커 중복 없음")
    /// 상세가 가려졌다가 다시 표시될 때 같은 엔진을 재개한다.
    let cover = UIViewController()
    self.navigation.pushViewController(cover, animated: false)
    try await self.wait { !maps[1].active }
    self.navigation.popViewController(animated: false)
    try await self.wait { maps[1].active }
    self.record(maps.count == 2 && !pin.isHidden, "상세 복귀 시 기존 지도 재활성화")
    /// 유효한 장소 좌표가 있어 HTTP 요청은 사진만 발생한다.
    let expected = ["/photo": 2]
    self.write("일반 상세 · 재시도 대기")
    try await self.wait {
      expected.keys.allSatisfy { DetailProtocol.requests[$0, default: 0] >= 2 }
    }
    self.close(screen)
    try await self.wait { DetailProtocol.stopped.isSuperset(of: expected.keys) }
    self.record(DetailProtocol.requests == expected, "연속 재시도 중복 및 추가 HTTP 요청 없음")
    try await self.wait { !maps[1].active && maps[1].delegate == nil }
    self.record(map.isHidden && !photo.isUserInteractionEnabled, "종료 후 사진 취소와 지도 정리")

    /// 원격 사진을 쓰던 뷰에 기본 이미지를 표시하면 이전 안내가 남지 않아야 한다.
    let hero = screen.value(forKey: "heroImageView") as! PlaceDetailPhotoView
    hero.configure(name: place.name, category: place.category, url: nil)
    self.record(
      hero.image != nil && photo.isHidden && !hero.isAccessibilityElement,
      "기본 사진은 상태 버튼과 별도 음성 안내 없이 표시"
    )
  }

  /// 저장소에서 다시 읽은 장소가 같은 하트와 길찾기 목적지로 연결되는지 확인한다.
  ///
  /// - Parameters:
  ///   - place: 저장할 일반 장소다.
  ///   - store: 상세와 공유하는 기기 저장소다.
  /// - Throws: 저장소 조회나 화면 전환이 실패하면 오류를 전달한다.
  private func checkSavedPlace(_ place: Place, store: CoreDataFavoritesStore) async throws {
    try store.save(place, recommendation: nil)
    guard
      let saved = try store.loadFavorites().first?.place
    else {
      self.record(false, "저장한 장소 복원")
      return
    }

    /// 즐겨찾기에서 복원한 일반 상세다.
    let screen = UIStoryboard(name: "PlaceDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "PlaceDetail") as! PlaceDetailViewController

    /// 저장 장소에서도 지도 준비가 지연되는 상황을 재현한다.
    let pending = DetailMap()
    screen.makeMapDisplay = { pending }
    /// 하단 버튼이 전달한 실제 장소다.
    var destination: Place?
    screen.configure(
      with: saved,
      isFavorite: try store.isFavorite(saved),
      onToggleFavorite: { try store.toggleFavorite($0) },
      onStartWalkingRoute: { destination = $0 }
    )
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { screen.viewIfLoaded?.window != nil }
    try await self.wait { pending.active }
    /// 지도 준비가 지연될 때 표시할 재시도 버튼이다.
    let retry = screen.value(forKey: "mapRetryButton") as! UIButton

    try await Task.sleep(for: .seconds(16))

    self.record(!retry.isHidden && !pending.active, "일반 상세 15초 무응답 시 재시도")
    /// 저장된 장소의 하트 버튼이다.
    let heart = screen.value(forKey: "favoriteButton") as! UIButton
    /// 저장된 장소의 길찾기 버튼이다.
    let route = screen.value(forKey: "routeButton") as! UIButton
    self.record(heart.accessibilityLabel == "즐겨찾기 취소", "저장한 장소의 하트 복원")
    route.sendActions(for: .touchUpInside)
    self.record(destination == place, "즐겨찾기 복원 후 목적지와 상세 일치")
    heart.sendActions(for: .touchUpInside)
    self.record(try store.loadFavorites().isEmpty, "복원한 장소 해제")
    self.close(screen)
    try await self.wait { screen.viewIfLoaded?.window == nil }
  }

  /// 이전 지도의 응답과 상세 종료 후의 타임아웃이 화면을 바꾸지 않는지 검사한다.
  ///
  /// - Parameters:
  ///   - place: 추천 활동을 포함하는 장소다.
  ///   - store: 즐겨찾기를 기록할 기기 저장소다.
  /// - Throws: 저장이나 화면 전환이 실패하면 오류를 전달한다.
  private func checkRecommendation(_ place: Place, store: CoreDataFavoritesStore) async throws {
    /// 추천 결과에서 여는 실제 화면이다.
    let screen = UIStoryboard(name: "RecommendationDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "RecommendationDetail")
      as! RecommendationDetailViewController

    /// 재시도 전후 지도 객체를 별도로 유지한다.
    var maps: [DetailMap] = []
    /// 길찾기 요청으로 전달된 원본 장소다.
    var destination: Place?
    screen.viewModel = RecommendationDetailViewModel(place: place, store: store)
    screen.onPreviewWalkingRoute = { destination = $0 }
    screen.makeMapDisplay = {
      /// SDK에 접속하지 않는 지도 대역이다.
      let map = DetailMap()
      maps.append(map)
      return map
    }
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { screen.viewIfLoaded?.window != nil }
    screen.view.layoutIfNeeded()
    /// 미니 지도까지 실제 상세 화면을 스크롤한다.
    let scroll = screen.value(forKey: "detailScrollView") as! UIScrollView
    /// 지도 컨테이너를 스크롤 콘텐츠 좌표로 변환한다.
    let host = screen.value(forKey: "mapContainerView") as! UIView
    /// 스크롤 콘텐츠 좌표에 있는 미니 지도 영역이다.
    let rect = host.convert(host.bounds, to: scroll)
    try await self.wait { maps.first?.active == true }
    scroll.scrollRectToVisible(rect, animated: false)
    scroll.delegate?.scrollViewDidEndDragging?(scroll, willDecelerate: true)
    self.record(maps[0].refreshCount == 0, "관성 스크롤 중 중복 갱신 방지")
    scroll.delegate?.scrollViewDidEndDecelerating?(scroll)
    scroll.delegate?.scrollViewDidEndDragging?(scroll, willDecelerate: false)
    self.record(maps[0].refreshCount == 2, "두 가지 스크롤 종료 시 추천 지도 갱신")
    self.record(maps.count == 1 && maps[0].attachments == 1, "스크롤 후 추천 지도 재사용")
    /// 지도 실패 시 표시할 재시도 버튼이다.
    let retry = screen.value(forKey: "mapRetryButton") as! UIButton
    maps[0].delegate?.mapDisplay(maps[0], didFailWith: "offline")
    self.record(!retry.isHidden, "추천 지도 오류에서 재시도 표시")

    try await self.checkControls(screen, store: store, place: place)

    self.record(destination == place, "지도 오류 중에도 추천 목적지 전달")
    retry.sendActions(for: .touchUpInside)
    retry.sendActions(for: .touchUpInside)
    guard
      maps.count == 2
    else {
      self.record(false, "재시도 시 지도 한 번만 교체")
      return
    }

    screen.mapDisplay(maps[0], didFailWith: "late")
    self.record(maps[0].delegate == nil && !maps[0].active && retry.isHidden, "이전 지도 오류 무시")
    self.record(maps[1].content.markers.first?.id == place.id, "새 지도에 선택한 장소 복원")
    self.write("추천 상세 · 열린 화면의 15초 무응답 확인")

    try await Task.sleep(for: .seconds(16))

    self.record(!retry.isHidden && maps[1].active, "열린 화면에서는 제한 시간 후 재시도 표시")
    retry.sendActions(for: .touchUpInside)
    guard
      maps.count == 3,
      maps[2].active,
      retry.isHidden
    else {
      self.record(false, "제한 시간 경과 후 지도 재시도")
      return
    }

    self.close(screen)
    self.write("추천 상세 · 종료 후 15초 제한 시간 경과 확인")

    try await Task.sleep(for: .seconds(16))

    self.record(
      screen.viewIfLoaded?.window == nil && !maps[2].active && retry.isHidden,
      "지도 일시정지 및 종료 후 타임아웃 무시"
    )
  }
}

/// 두 스토리보드에 연결된 공통 버튼의 실제 동작을 확인한다.
extension IntegrationChecks {
  /// 화면에 표시된 버튼이 다른 버튼에 가리지 않고 입력을 받는지 검사한다.
  ///
  /// - Parameters:
  ///   - button: 터치할 버튼이다.
  ///   - view: 화면의 기준 뷰다.
  /// - Returns: 버튼 중심을 눌러 해당 동작을 실행할 수 있으면 참이다.
  private func tappable(_ button: UIButton, in view: UIView) -> Bool {
    /// 터치 영역을 화면 기준으로 환산한다.
    let frame = button.convert(button.bounds, to: view)
    /// 버튼의 중심 좌표다.
    let center = CGPoint(x: frame.midX, y: frame.midY)
    return button.isEnabled && frame.width >= 44 && frame.height >= 44
      && view.hitTest(center, with: nil) === button
  }

  /// 소개 길이와 화면 테마를 바꾸고 저장·공유·길찾기 버튼을 누른다.
  ///
  /// - Parameters:
  ///   - screen: 일반 또는 추천 상세 화면이다.
  ///   - store: 하트를 누른 결과를 조회할 저장소다.
  ///   - place: 화면에 전달한 원본 장소다.
  /// - Throws: 저장소 조회 또는 공유 창 표시가 실패하면 오류를 전달한다.
  func checkControls(
    _ screen: UIViewController,
    store: CoreDataFavoritesStore,
    place: Place
  ) async throws {
    /// 접근성 이름이 설정된 상단 공유 버튼이다.
    guard
      let share = screen.view.subviews.compactMap({ $0 as? UIButton })
        .first(where: { $0.accessibilityLabel == "장소 공유" })
    else {
      self.record(false, "공유 버튼 누락")
      return
    }

    /// 현재 장소의 저장 상태를 나타낸다.
    let heart = screen.value(forKey: "favoriteButton") as! UIButton
    /// 상세 유형에 맞는 길찾기 버튼이다.
    let key = place.recommendation == nil ? "routeButton" : "walkingButton"
    /// 스크롤 영역과 분리된 하단 버튼이다.
    let route = screen.value(forKey: key) as! UIButton
    /// 긴 소개를 펼치는 실제 스택이다.
    let summary = screen.value(forKey: "summaryView") as! PlaceSummaryView
    /// 본문 레이블이다.
    let label = summary.value(forKey: "summaryLabel") as! UILabel
    /// 접힘 상태를 바꿀 버튼이다.
    let toggle = summary.value(forKey: "toggleButton") as! UIButton
    screen.view.layoutIfNeeded()
    /// 펼치기 전 하단 버튼의 위치다.
    let frame = route.convert(route.bounds, to: screen.view)
    self.record(!toggle.isHidden && label.numberOfLines == 4, "긴 소개 4줄 미리보기")
    toggle.sendActions(for: .touchUpInside)
    screen.view.layoutIfNeeded()
    self.record(
      label.numberOfLines == 0 && frame == route.convert(route.bounds, to: screen.view)
        && self.tappable(route, in: screen.view),
      "소개를 펼쳐도 길찾기 위치 유지"
    )
    toggle.sendActions(for: .touchUpInside)
    self.record(label.numberOfLines == 4, "소개 다시 접기")
    screen.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
    screen.view.layoutIfNeeded()
    self.record(
      !toggle.isHidden && self.tappable(route, in: screen.view),
      "큰 글씨에서 더보기와 길찾기 유지"
    )
    screen.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
    for style in [UIUserInterfaceStyle.light, .dark] {
      screen.overrideUserInterfaceStyle = style
      screen.view.layoutIfNeeded()
      self.record(
        self.tappable(share, in: screen.view) && self.tappable(heart, in: screen.view)
          && !share.frame.intersects(heart.frame),
        "공유와 하트 터치 영역 분리 · \(style == .dark ? "다크" : "라이트")"
      )
    }
    heart.sendActions(for: .touchUpInside)
    self.record(try store.isFavorite(place), "즐겨찾기 저장")
    share.sendActions(for: .touchUpInside)
    try await self.wait { screen.presentedViewController is UIActivityViewController }
    try await self.wait { screen.transitionCoordinator == nil }
    screen.dismiss(animated: false)
    try await self.wait { screen.presentedViewController == nil }
    self.record(try store.loadFavorites().count == 1, "공유 취소 후 저장 유지")
    heart.sendActions(for: .touchUpInside)
    self.record(try store.loadFavorites().isEmpty, "즐겨찾기 해제")
    route.sendActions(for: .touchUpInside)
  }

  /// 뒤로가기 버튼을 눌러 이전 화면으로 복귀한다.
  ///
  /// - Parameter screen: 닫을 상세 화면이다.
  func close(_ screen: UIViewController) {
    /// 스토리보드에 연결된 뒤로가기 버튼이다.
    let back = screen.value(forKey: "backButton") as! UIButton
    self.record(self.tappable(back, in: screen.view), "뒤로가기 터치 가능")
    back.sendActions(for: .touchUpInside)
    self.record(self.navigation.viewControllers.count == 1, "상세 종료 및 이전 화면 복귀")
  }
}

/// 길찾기 조회 중 발생하는 입력과 안내 화면의 지도 인계를 확인한다.
extension IntegrationChecks {
  /// 추천 상세에서 터치 취소와 같은 요청으로 길찾기 전환을 확인한다.
  ///
  /// - Parameters:
  ///   - screen: 실제 활동 결정 버튼과 길찾기 버튼이 있는 추천 상세다.
  ///   - service: 도보 응답 시점을 제어하는 테스트 서비스다.
  ///   - coordinator: 길찾기 화면을 여는 동안 유지할 지도 코디네이터다.
  /// - Throws: 조회나 화면 전환이 제한 시간 안에 끝나지 않으면 실패한다.
  private func checkRecommendationDirections(
    _ screen: RecommendationDetailViewController,
    service: PendingPreviewService,
    coordinator: MainMapCoordinator
  ) async throws {
    guard
      let map = screen.preparedWalkingMap as? DetailMap
    else {
      self.record(false, "추천 길찾기 지도 준비")
      return
    }

    self.record(service.requests == 0, "추천 상세 진입만으로 경로를 요청하지 않음")
    screen.originButton.sendActions(for: .touchDown)
    try await self.wait { service.requests == 1 }
    screen.originButton.sendActions(for: .touchUpOutside)
    try await self.wait { service.cancelled }
    self.record(self.navigation.topViewController === screen, "추천 길찾기 터치 취소 시 상세 유지")

    screen.originButton.sendActions(for: .touchDown)
    try await self.wait { service.requests == 2 }
    self.record(self.navigation.topViewController === screen, "추천 상세에서 손을 떼기 전 조회 시작")
    screen.originButton.sendActions(for: .touchUpInside)
    try await self.wait {
      self.navigation.topViewController is WalkingDirectionsViewController
        && self.navigation.transitionCoordinator == nil
    }
    /// 지도 엔진이 경로보다 먼저 준비되는 추천 상세 진입이다.
    let editor = self.navigation.topViewController as! WalkingDirectionsViewController
    /// 화면에 노출되는 지도와 진행 상태를 실제 스토리보드에서 검사한다.
    let host = editor.value(forKey: "mapView") as! UIView
    /// 지도와 경로를 함께 준비할 때의 진행 표시기다.
    let spinner = editor.value(forKey: "loadingSpinner") as! UIActivityIndicatorView
    map.delegate?.mapDisplayDidBecomeReady(map)
    self.record(
      host.alpha == 0 && spinner.isAnimating && map.content.route?.points == nil,
      "추천 길찾기에서 지도 준비 후에도 핀만 있는 화면 숨김"
    )
    service.canRespond = true
    try await self.wait { map.content.route?.points != nil }
    self.record(
      host.alpha == 1 && !host.isHidden && !spinner.isAnimating,
      "추천 경로 응답 직후 지도와 경로 함께 표시"
    )
    self.record(
      screen.walkingCoordinator === coordinator && service.requests == 2
        && map.content.route?.origin == Coordinate(latitude: 37.541, longitude: 127.05)
        && map.content.route?.destination == screen.viewModel?.place.coordinate,
      "추천 길찾기 탭 확정 후 실제 출발지 경로를 추가 요청 없이 표시"
    )
    self.navigation.popViewController(animated: false)
    try await self.wait { screen.preparedWalkingMap != nil }
  }

  /// 실제 상세 버튼과 화면 전환을 사용해 같은 곳을 두 번 열어 본다.
  ///
  /// - Parameter place: 두 번 모두 같은 좌표를 사용할 목적지다.
  /// - Throws: 상세 복귀나 지도 표시가 지연되면 검사 오류를 전달한다.
  private func checkReopeningDirections(_ place: Place) async throws {
    /// 요청 횟수와 응답을 제어할 도보 서비스다.
    let service = PendingPreviewService()
    service.canRespond = true
    /// 두 번 모두 같은 위치를 반환한다.
    let location = DecisionLocation()

    /// 실제 길찾기 세그웨이를 준비할 지도 코디네이터다.
    let coordinator = MainMapCoordinator(
      navigationController: self.navigation,
      dependencies: AppDependencies(
        walkingRouteService: service,
        locationService: location,
        mapDisplayFactory: { DetailMap() }
      )
    )

    /// 실제 하단 길찾기 버튼이 있는 장소 상세다.
    let screen: PlaceDetailViewController = UIStoryboard(name: "PlaceDetail", bundle: nil)
      .instantiateViewController(identifier: "PlaceDetail")

    screen.walkingCoordinator = coordinator
    screen.originService = location
    screen.makeMapDisplay = { DetailMap() }
    screen.configure(
      with: place,
      onToggleFavorite: { _ in false },
      onStartWalkingRoute: { coordinator.startWalkingRoute(to: $0) }
    )
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { screen.preparedWalkingMap != nil }
    self.record(service.requests == 0, "상세만 열었을 때 도보 조회 없음")
    for attempt in 1...2 {
      /// 상세에서 준비한 길찾기 전용 지도다.
      guard
        let map = screen.preparedWalkingMap as? DetailMap
      else {
        self.record(false, "상세의 길찾기 지도 준비")
        return
      }

      screen.originButton.sendActions(for: .touchUpInside)
      try await self.wait {
        map.content.route?.points != nil && self.navigation.transitionCoordinator == nil
      }
      /// 최초 응답과 재사용 경로가 모두 지도보다 먼저 준비된 경우다.
      let editor = self.navigation.topViewController as! WalkingDirectionsViewController
      /// 실제 지도 준비 이벤트 전후의 표시 상태를 확인한다.
      let host = editor.value(forKey: "mapView") as! UIView
      self.record(host.alpha == 0, "일반 상세 진입 시 지도 준비 전까지 대기")
      map.delegate?.mapDisplayDidBecomeReady(map)
      self.record(
        host.alpha == 1 && !host.isHidden && map.content.route?.destination == place.coordinate
          && service.requests == 1,
        "길찾기 진입 \(attempt)회 · 도보 조회 총 한 번"
      )
      self.navigation.popViewController(animated: false)
      try await self.wait { screen.preparedWalkingMap != nil }
    }
    self.navigation.popViewController(animated: false)
  }

  /// 응답을 보류한 채 탭을 바꿔 이전 경로가 노출되지 않는지 확인한다.
  ///
  /// - Parameter place: 네 이동 수단에서 유지할 목적지다.
  /// - Throws: 지도 전환이나 모의 서비스 응답이 지연되면 오류를 전달한다.
  private func checkModeLoading(_ place: Place) async throws {
    /// 각 탭의 응답을 한 번씩 허용하는 서비스다.
    let service = PendingPreviewService()
    defer { service.canRespond = true }
    /// 네 이동 수단이 공유하는 지도다.
    let map = DetailMap()
    /// 고정된 출발 위치를 제공한다.
    let location = DecisionLocation()

    /// 이동 수단별 실제 버튼과 조회 흐름을 확인할 화면이다.
    let editor: WalkingDirectionsViewController = UIStoryboard(
      name: "WalkingDirections",
      bundle: nil
    )
      .instantiateViewController(identifier: "WalkingDirections")

    editor.initialOrigin = try await location.currentCoordinate()

    editor.configure(
      dependencies: AppDependencies(
        walkingRouteService: service,
        bicycleRouteService: service,
        drivingRouteService: service,
        transitRouteService: service,
        locationService: location
      ),
      destination: place,
      map: map
    )
    self.navigation.pushViewController(editor, animated: false)
    defer { self.navigation.popViewController(animated: false) }
    try await self.wait { editor.viewIfLoaded?.window != nil && map.content.route != nil }
    map.delegate?.mapDisplayDidBecomeReady(map)
    self.checkMapIcons(
      on: editor,
      keys: ["locateButton", "zoomInButton", "zoomOutButton", "swapButton", "previewBackButton"]
    )
    /// 실제 이동 수단 버튼을 포함하는 영역이다.
    let tabs = editor.value(forKey: "transportControl") as! UIStackView
    /// 이전 지도가 노출되는지 검사할 영역이다.
    let host = editor.value(forKey: "mapView") as! UIView
    /// 네 탭에서 같은 진행 표시기를 사용한다.
    let spinner = editor.value(forKey: "loadingSpinner") as! UIActivityIndicatorView
    /// 대중교통의 빈 결과를 알리는 영역이다.
    let empty = editor.value(forKey: "transitEmptyView") as! UIView
    /// 자전거 응답을 기다리지 않고 자동차로 바꾼 뒤 대중교통에서 도보로 복귀한다.
    let modes: [RouteTransportMode] = [.walking, .bicycle, .driving, .bicycle, .transit, .walking]
    for (index, mode) in modes.enumerated() {
      service.canRespond = false
      service.returnsNoRoute = mode == .transit
      if index > 0 {
        /// 스토리보드에 연결된 해당 이동 수단 탭이다.
        let tab = tabs.arrangedSubviews.first { $0.tag == mode.rawValue } as! UIButton
        tab.sendActions(for: .touchUpInside)
      }
      try await self.wait { service.requests == index + 1 }
      self.record(
        spinner.isAnimating && spinner.accessibilityLabel?.contains(mode.title) == true
          && host.alpha == 0 && !tabs.isHidden && empty.isHidden,
        "\(mode.title) 조회 중 이전 지도 숨김과 공통 진행 표시"
      )
      if index == 1 {
        continue
      }
      service.canRespond = true
      try await self.wait { !spinner.isAnimating }
      if mode == .transit {
        self.record(!empty.isHidden && host.isHidden, "대중교통 빈 결과로 전환")
      } else {
        self.record(
          !host.isHidden && host.alpha == 1 && map.content.route?.mode == mode
            && map.content.route?.points != nil
            && map.content.route?.destination == place.coordinate,
          "\(mode.title) 응답 후 선택한 경로만 표시"
        )
      }
    }
  }

  /// 화면 이탈로 취소된 도보 조회는 같은 화면으로 돌아온 경우에만 다시 시작한다.
  ///
  /// - Parameter place: 경로 응답을 기다리는 목적지다.
  /// - Throws: 위치 확인이나 화면 복귀가 완료되지 않으면 검사 오류를 전달한다.
  private func checkInterruptedPreview(_ place: Place) async throws {
    /// 응답을 보류해 길찾기 화면이 가려지는 상황을 재현한다.
    let service = PendingPreviewService()
    defer { service.canRespond = true }
    /// 준비 완료를 직접 전달할 지도다.
    let map = DetailMap()
    /// 현재 위치를 고정하는 서비스다.
    let location = DecisionLocation()

    /// 다른 화면을 닫고 다시 표시할 도보 미리보기다.
    let editor: WalkingDirectionsViewController = UIStoryboard(
      name: "WalkingDirections",
      bundle: nil
    )
      .instantiateViewController(identifier: "WalkingDirections")

    editor.initialOrigin = try await location.currentCoordinate()

    editor.configure(
      dependencies: AppDependencies(walkingRouteService: service, locationService: location),
      destination: place,
      map: map
    )
    self.navigation.pushViewController(editor, animated: false)
    try await self.wait { service.requests == 1 && map.content.route != nil }
    map.delegate?.mapDisplayDidBecomeReady(map)
    self.navigation.pushViewController(UIViewController(), animated: false)
    try await self.wait { service.cancelled }
    self.navigation.popViewController(animated: false)
    try await self.wait { service.requests == 2 }
    service.canRespond = true
    try await self.wait { map.content.route?.points != nil }
    /// 중단된 진행 화면 대신 완성된 경로가 표시되는지 확인한다.
    let host = editor.value(forKey: "mapView") as! UIView
    self.record(host.alpha == 1 && !host.isHidden, "도보 조회 중단 후 복귀 시 경로 표시")
    self.navigation.popViewController(animated: false)
  }

  /// 경로를 기다리는 동안 시작을 누르거나 상세로 돌아가는 두 가지 경우를 검사한다.
  ///
  /// - Parameters:
  ///   - place: 상세에서 선택한 목적지다.
  ///   - closeEarly: 응답 전에 미리보기를 닫으면 참이다.
  /// - Throws: 화면 전환이나 경로 조회가 끝나지 않으면 검사 오류를 전달한다.
  private func checkPreview(_ place: Place, closeEarly: Bool) async throws {
    /// 사용자가 시작을 누른 뒤 응답을 허용하는 모의 서비스다.
    let service = PendingPreviewService()
    defer { service.canRespond = true }
    /// 미리보기에서 안내로 전달할 지도다.
    let display = DetailMap()
    /// 고정 좌표를 사용하는 위치 서비스다.
    let location = DecisionLocation()

    /// 앱과 같은 방식으로 미리보기와 안내가 서비스를 공유한다.
    let dependencies = AppDependencies(
      walkingRouteService: service,
      locationService: location,
      mapDisplayFactory: { DetailMap() }
    )

    /// 상세에서 전환할 길찾기 화면이다.
    let editor: WalkingDirectionsViewController = UIStoryboard(
      name: "WalkingDirections",
      bundle: nil
    )
      .instantiateViewController(identifier: "WalkingDirections")

    editor.initialOrigin = try await location.currentCoordinate()

    editor.configure(dependencies: dependencies, destination: place, map: display)
    /// 안내가 시작되면 전달받은 경로를 보관한다.
    var received: WalkingRoute?
    editor.onStartGuidance = { _, _, route in received = route }
    try await self.wait { service.requests == 1 }
    self.record(!editor.isViewLoaded, "지도 연결 전 도보 조회 시작")
    self.navigation.pushViewController(editor, animated: false)
    try await self.wait { editor.viewIfLoaded?.window != nil && display.content.route != nil }
    /// 실제 스토리보드의 안내 시작 버튼이다.
    let start = editor.value(forKey: "startButton") as! UIButton
    start.sendActions(for: .touchUpInside)
    self.record(!start.isEnabled && received == nil, "조회 중 안내 시작 한 번만 대기")
    if closeEarly {
      self.navigation.popViewController(animated: false)
      try await self.wait { service.cancelled }
      self.record(received == nil && service.requests == 1, "복귀 시 보류한 안내와 조회 취소")
      return
    }

    service.canRespond = true
    try await self.wait { received != nil }
    self.record(service.requests == 1 && !service.cancelled, "첫 경로를 재조회 없이 전달")

    /// 미리보기 전부터 표시하던 홈 지도 화면이다.
    let home: MainMapViewController = UIStoryboard(name: "MainMap", bundle: nil)
      .instantiateViewController(identifier: "MainMapViewController")

    home.viewModel = MainMapViewModel(
      placeSearchService: dependencies.placeSearchService,
      walkingRouteService: service
    )
    home.mapDisplay = DetailMap()
    home.loadViewIfNeeded()
    home.startGuidance(
      from: editor,
      currentLocation: try await location.currentCoordinate(),
      destination: place,
      route: received
    )
    self.record(
      home.mapDisplay === display && display.camera == nil
        && display.content.route?.points == received?.coordinates && service.requests == 1,
      "안내 전환 시 지도와 경로 유지 및 홈 카메라 이동 방지"
    )
    self.navigation.popViewController(animated: false)
  }

  /// 현재 창에서 공통 결과 안내의 문구만 읽는다.
  ///
  /// - Returns: 창에 남아 있는 결과 안내 목록이다.
  private func bannerMessages() -> [String] {
    self.navigation.view.window?.subviews
      .filter { $0.accessibilityIdentifier == "result.banner" }
      .flatMap { $0.subviews.compactMap { ($0 as? UILabel)?.text } } ?? []
  }
}
