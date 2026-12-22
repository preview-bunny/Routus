import UIKit

/// 첫 응답 실패 후 재시도와 동의 철회에 맞는 모의 응답을 제공한다.
@MainActor
private final class ExampleService {
  /// 화면에서 처음 선택한 공통 예시다.
  let example: SampleRecommendationDetailService
  /// 재진입 시 추가 요청이 없는지 확인할 횟수다.
  private(set) var count = 0

  /// 공통 응답을 준비한다.
  ///
  /// - Parameter id: 공통 사례 이름이다.
  /// - Throws: 파일이나 사례가 없으면 실패한다.
  init(_ id: String) throws {
    self.example = try SampleRecommendationDetailService(caseID: id)
  }
}

/// 예제 응답으로 추천 상세 조회를 재현한다.
extension ExampleService: RecommendationDetailService {
  /// 동의 여부를 확인하고 공통 응답을 재생한다.
  ///
  /// - Parameter request: 상세 화면이 보낸 요청이다.
  /// - Returns: 해당 사례의 설명이다.
  /// - Throws: 사례에 지정된 HTTP 오류를 전달한다.
  func detail(_ request: RecommendationDetailRequest) async throws -> RecommendationDetail {
    self.count += 1
    guard
      request.placeID == self.example.request.placeID,
      request.activityID == self.example.request.activityID
    else {
      throw RecommendationDetailError.invalidRequest
    }

    if request.allowPersonalization != true {
      /// 미동의 사례는 동의 필드를 생략한다.
      let sample = try SampleRecommendationDetailService(caseID: "noPersonalization")

      return try await sample.detail(sample.request)
    }
    if self.count > 1 {
      /// 일시 실패 후 정상 응답을 돌려준다.
      let sample = try SampleRecommendationDetailService(caseID: "normal")

      return try await sample.detail(sample.request)
    }

    return try await self.example.detail(request)
  }
}

/// 실제 화면에 공통 응답과 기기 내 임시 저장소를 연결한다.
extension IntegrationChecks {
  /// 공통 상세 사례를 하나씩 검증한다.
  ///
  /// - Throws: 응답 또는 스토리보드 연결 오류를 전달한다.
  func run() async throws {
    try await self.checkAppearance()

    /// 시뮬레이터 전용 저장소다.
    let store = try CoreDataFavoritesStore()
    for id in [
      "normal", "noPersonalization", "noComparison", "twoComparisons", "noWeather",
      "fallback", "unavailable", "expired", "comparisonRemoved", "invalid"
    ] {
      try await self.check(id, store: store)
    }

    try await self.checkResultsFeedback(store: store)

    try await self.checkSavedReturn()

    try await self.checkMonthlyHistory()
  }

  /// 테스트용 검색 한 건을 열고 로딩과 최종 표시 상태를 확인한다.
  ///
  /// - Parameters:
  ///   - id: 공통 사례 이름이다.
  ///   - store: 기기 내 테스트 저장소다.
  /// - Throws: 데이터가 없거나 화면 전환이 지연되면 실패한다.
  private func check(_ id: String, store: CoreDataFavoritesStore) async throws {
    /// 재시도를 제어하는 상세 서비스다.
    let service = try ExampleService(id)
    /// 상세와 짝을 이루는 실제 목록 예시다.
    let search = try SamplePlaceSearchService(caseID: service.example.searchCaseID)

    /// 설명 가능한 활동과 검색 요약을 연결한다.
    var response = try await search.search(
      .conditions(center: SamplePlaceSearchService.center, keyword: nil, filters: .init())
    )

    /// 공통 사례에 기록된 선택이다.
    let request = service.example.request
    response.detailContext = request.detailContext
    guard
      let place = response.places.first(where: { $0.id == request.placeID }),
      let now = search.clock,
      let session = RecommendationDetailSession(
        service: service,
        response: response,
        deadline: now.addingTimeInterval(3600),
        allowPersonalization: request.allowPersonalization == true,
        now: { now }
      )
    else {
      throw CocoaError(.fileReadCorruptFile)
    }

    session.update(
      hiddenPlaceIDs: Set(request.hiddenPlaceIDs),
      allowPersonalization: request.allowPersonalization == true
    )
    /// 테스트 화면에 연결할 실제 상세 상태다.
    let binding = RecommendationDetailBinding(session: session, place: place)

    /// 실제 화면의 조건과 같은 입력을 사용한다.
    let context = RecommendationDetailViewModel.Context(
      candidates: response.places,
      budget: nil,
      hoursVerified: true,
      explanation: binding
    ) { _, _ in
      ActivityExecution.Schedule(
        origin: place.coordinate,
        isEstimated: false,
        departureAt: now,
        walkingSeconds: 300,
        activitySeconds: 1200,
        earliestArrivalAt: nil,
        latestArrivalAt: now.addingTimeInterval(600),
        endAt: now.addingTimeInterval(1500),
        deadline: now.addingTimeInterval(3600)
      )
    }

    /// 실제 앱과 같은 스토리보드 화면이다.
    let screen = UIStoryboard(name: "RecommendationDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "RecommendationDetail")
      as! RecommendationDetailViewController

    screen.viewModel = .init(place: place, store: store, context: context)
    screen.makeMapDisplay = { DetailMap() }
    screen.onPreviewWalkingRoute = { _ in }
    screen.decisionCoordinator = ActivityDecisionCoordinator { _, _, _ in
      throw CocoaError(.userCancelled)
    }
    if id == "twoComparisons" {
      screen.overrideUserInterfaceStyle = .dark
    }
    self.navigation.pushViewController(screen, animated: false)
    defer {
      binding.deactivate()
      self.navigation.popViewController(animated: false)
    }
    try await self.wait { screen.viewIfLoaded?.window != nil }
    binding.activate()
    /// 설명만 기다리는 화면과 결정 버튼을 구분한다.
    let loading = screen.value(forKey: "loadingView") as! UIView
    /// 만료 시 차단할 실제 버튼이다.
    let decision = screen.value(forKey: "decisionButton") as! UIButton
    self.record(!loading.isHidden && decision.isEnabled, "\(id) 로딩 중 결정 가능")
    /// 상단 추천 카드 전체를 대신하는 자리 표시다.
    let placeholder = screen.value(forKey: "reasonPlaceholder") as! UIStackView
    /// 상세 응답이 없을 때 짧은 설명을 복원한다.
    let reason = screen.value(forKey: "reasonLabel") as! UILabel
    /// 제목과 함께 표시할 추천 활동명이다.
    let activity = screen.value(forKey: "activityLabel") as! UILabel
    /// 응답 전에는 활동명과 함께 가리는 카드 제목이다.
    let title = screen.value(forKey: "reasonTitleLabel") as! UILabel
    screen.view.layoutIfNeeded()
    self.record(
      !placeholder.isHidden && placeholder.bounds.height > 0 && reason.isHidden
        && reason.text == nil && title.isHidden && activity.isHidden,
      "\(id) 상단 이유와 하단 설명 동시 대기"
    )
    /// 두 영역에 같은 애니메이션을 사용하고 동작 줄이기 설정을 존중한다.
    let layers = [placeholder.layer, loading.layer]
    self.record(
      layers.allSatisfy { layer in
        /// 동작 줄이기가 켜지면 밝기 애니메이션도 사라져야 한다.
        let isStill = layer.animation(forKey: "explanationPulse") == nil
        return isStill == UIAccessibility.isReduceMotionEnabled
      },
      "\(id) 상하단 밝기 변화 일치"
    )
    if id == "normal" {
      try self.capture(screen, id: "reason-loading")
    }
    try await self.wait { binding.state != .loading }
    self.record(
      placeholder.isHidden && loading.isHidden && !title.isHidden
        && layers.allSatisfy { $0.animation(forKey: "explanationPulse") == nil },
      "\(id) 대기 표시 동시 종료"
    )
    if id == "normal" {
      /// 로딩이 끝난 뒤 내용이 펼쳐지지 않고 투명도만 달라져야 하는 영역이다.
      let content = ["reasonContent", "sectionsStack"].map { screen.value(forKey: $0) as! UIView }
      self.record(
        content.allSatisfy { view in
          (view.layer.animationKeys() ?? []).allSatisfy { $0 == "opacity" }
        },
        "추천 이유와 상세 설명의 위치 및 크기 애니메이션 없음"
      )
    }
    /// 재시도 영역이다.
    let failure = screen.value(forKey: "failureView") as! UIStackView
    self.record(loading.isHidden && (failure.isHidden == (id != "unavailable")), "\(id) 상태")
    if id == "invalid" || id == "unavailable" {
      self.record(reason.text == place.recommendation?.reason, "\(id) 짧은 설명 유지")
    }
    if id == "invalid" {
      self.record(binding.state == .basic && decision.isEnabled, "잘못된 요청은 기본 화면")
      return
    }
    if id == "expired" {
      binding.refresh()
      self.record(binding.state == .expired && !decision.isEnabled, "만료 후 결정 제한")
      return
    }
    if id == "unavailable" {
      self.record(decision.isEnabled && binding.state == .retryable, "실패 중 결정 가능")
      (failure.arrangedSubviews.last as? UIButton)?.sendActions(for: .touchUpInside)
      self.record(!placeholder.isHidden && !loading.isHidden, "재시도 시 두 영역 동시 대기")
      try await self.wait { binding.state != .loading }
      self.record(service.count == 2 && failure.isHidden, "설명 재시도")
    }
    guard
      case .loaded(let detail) = binding.state
    else {
      self.record(false, "\(id) 상세 응답 누락")
      return
    }

    self.record(
      !reason.isHidden && title.text == "지금 추천하는 이유"
        && activity.isHidden == (activity.text?.isEmpty != false || activity.text == place.name),
      "\(id) 추천 제목과 유효한 활동명 복원"
    )
    /// 영역과 제목의 숨김을 함께 확인한다.
    let taste = screen.value(forKey: "tasteLabel") as! UILabel
    /// 표시된 비교 후보 이름과 설명이다.
    let comparison = screen.value(forKey: "comparisonStack") as! UIStackView
    /// 서버에서 받은 순서와 시간을 확인한다.
    let steps = screen.value(forKey: "stepsStack") as! UIStackView
    /// 핵심 단어 목록이다.
    let keywords = screen.value(forKey: "keywordsStack") as! UIStackView
    screen.view.layoutIfNeeded()
    /// 순서가 바뀌거나 활동 시간이 본문에 섞이면 실패한다.
    let rows = steps.arrangedSubviews.compactMap { $0 as? UIStackView }
    self.record(
      rows.count == detail.steps.count && zip(rows, detail.steps).allSatisfy { row, step in
        self.labels(in: row) == ["\(step.minutes)분", step.text]
      },
      "\(id) 타임라인 순서와 소요 시간"
    )
    self.record(
      reason.text == detail.reason && taste.superview?.isHidden == (detail.personalization == nil)
        && comparison.superview?.isHidden == detail.comparisons.isEmpty
        && self.labels(in: keywords) == detail.keywords.map { "#" + $0 },
      "\(id) 설명·취향·비교·키워드"
    )
    self.record(
      comparison.arrangedSubviews.count == detail.comparisons.count,
      "\(id) 후보마다 한 장의 비교 카드"
    )
    for (card, item) in zip(comparison.arrangedSubviews, detail.comparisons) {
      /// 목록에 있는 비교 후보의 실제 장소명이다.
      let name = response.places.first { $0.id == item.placeID }?.name ?? "누락"
      /// 같은 후보의 이름과 두 설명이 한 카드에 들어갔는지 확인한다.
      let cardLabels = self.labels(in: card)
      self.record(
        cardLabels == [name + " 대비", item.advantage, item.tradeoff],
        "\(id) 비교 대상과 장단점"
      )
    }
    if id == "normal" || id == "twoComparisons" {
      /// 설명이 나타나는 도중 반투명한 장면을 캡처하지 않는다.
      let sections = screen.value(forKey: "sectionsStack") as! UIStackView
      try await self.wait { sections.layer.animationKeys()?.isEmpty != false }
      if id == "normal" {
        try await Task.sleep(for: .milliseconds(300))

        try self.capture(screen, id: "reason-loaded")
      }
      try self.capture(screen, id: id)
      if id == "normal" {
        screen.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge

        /// 긴 태그와 다수의 태그가 함께 있을 때도 줄을 바꾼다.
        let long = RecommendationDetail(
          placeID: detail.placeID,
          activityID: detail.activityID,
          reason: detail.reason,
          steps: detail.steps,
          personalization: detail.personalization,
          comparisons: detail.comparisons,
          keywords: ["긴키워드와여러줄표시확인", "산책", "무료", "휴식", "실내", "전시"]
        )

        try await Task.sleep(for: .milliseconds(100))

        binding.onChange?(.loaded(long))

        try await Task.sleep(for: .milliseconds(100))

        try self.capture(screen, id: "large")

        /// 짧은 단어가 한 글자씩 세로로 꺾이지 않는지 검사한다.
        let pills = keywords.arrangedSubviews.compactMap { $0 as? UIStackView }
          .flatMap { $0.arrangedSubviews }

        self.record(
          keywords.bounds.height > 100 && pills.count == long.keywords.count
            && pills
              .dropFirst()
              .allSatisfy { pill in
                guard let label = pill.subviews.first as? UILabel else { return false }

                return label.bounds.height <= label.font.lineHeight + 2
              },
          "큰 글자 긴 키워드 줄바꿈과 짧은 태그 한 줄 표시"
        )
      }
      binding.deactivate()
      binding.activate()
      self.record(service.count == 1 && reason.text == detail.reason, "재진입 캐시")
      session.update(
        hiddenPlaceIDs: Set(detail.comparisons.map(\.placeID)),
        allowPersonalization: true
      )
      self.record(comparison.superview?.isHidden == true, "숨긴 비교 접기")
      if id == "normal" {
        try self.checkFavorite(screen: screen, place: place, store: store)
      }
      session.update(hiddenPlaceIDs: [], allowPersonalization: false)
      self.record(
        binding.state == .loading && taste.superview?.isHidden == true
          && reason.isHidden && !placeholder.isHidden && !loading.isHidden,
        "동의 철회 즉시 이전 설명 제거"
      )
      try await self.wait { binding.state != .loading }
      guard
        case .loaded(let anonymous) = binding.state
      else {
        self.record(false, "철회 후 일반 설명 응답 누락")
        return
      }

      self.record(
        anonymous.personalization == nil && taste.superview?.isHidden == true
          && reason.text == anonymous.reason && service.count == 2,
        "동의 철회 후 일반 설명만 표시"
      )
      binding.deactivate()
      binding.activate()
      self.record(
        binding.state == .loaded(anonymous) && service.count == 2
          && taste.superview?.isHidden == true,
        "재진입해도 철회 이전 취향 문구 미노출"
      )
      session.reset()
      self.record(
        binding.state == .basic && reason.text == screen.viewModel?.reason
          && steps.arrangedSubviews.isEmpty && comparison.arrangedSubviews.isEmpty
          && keywords.arrangedSubviews.isEmpty,
        "검색 종료 시 생성 설명과 비교·태그 초기화"
      )
      guard
        let next = RecommendationDetailSession(
          service: service,
          response: response,
          deadline: now.addingTimeInterval(3600),
          now: { now }
        )
      else {
        throw CocoaError(.fileReadCorruptFile)
      }

      next.open(place)
      self.record(next.state == .loading, "같은 장소도 신규 검색에서는 다시 조회")
      try await self.wait { next.state != .loading }
      self.record(next.state == .loaded(anonymous) && service.count == 3, "신규 검색 상세 1회")
      next.reset()
    }
  }

  /// 생성 설명을 표시한 상태에서 저장·해제하고 안내와 저장 내용을 검사한다.
  ///
  /// - Parameters:
  ///   - screen: 실제 하트 버튼이 연결된 상세 화면이다.
  ///   - place: 검색 당시의 원본 장소와 추천 활동이다.
  ///   - store: 시뮬레이터에 격리된 저장소다.
  /// - Throws: 저장소를 읽거나 창을 찾지 못하면 실패한다.
  private func checkFavorite(
    screen: RecommendationDetailViewController,
    place: Place,
    store: CoreDataFavoritesStore
  ) throws {
    guard
      let window = screen.view.window,
      let button = screen.value(forKey: "favoriteButton") as? UIButton
    else {
      throw CocoaError(.fileReadUnknown)
    }

    button.sendActions(for: .touchUpInside)
    /// 저장 시에만 입자가 생기고 동작 줄이기 설정을 따르면 생략한다.
    let burst = button.layer.sublayers?.first { $0.name == "routus.favorite" }
    self.record(
      UIAccessibility.isReduceMotionEnabled ? burst == nil : burst?.sublayers?.count == 6,
      "저장 시 하트 입자 여섯 개와 동작 줄이기 설정 반영"
    )
    /// 원본의 짧은 추천 이유를 생성된 설명으로 덮어쓰지 않아야 한다.
    let saved = try store.loadFavorites()
    self.record(
      saved == [FavoritePlace(place: place, recommendation: place.recommendation)],
      "상세 설명을 열어도 즐겨찾기에는 원본 장소·활동만 저장"
    )
    self.record(
      button.accessibilityLabel == "즐겨찾기 취소"
        && self.labels(in: window).contains("즐겨찾기에 추가했어요"),
      "추가 안내와 하트 접근성 이름"
    )
    button.sendActions(for: .touchUpInside)
    self.record(burst?.superlayer == nil, "연속 해제 시 이전 하트 입자 제거")
    /// 연속 입력 직후 창에 남은 안내 문구다.
    let messages = self.labels(in: window)
    /// 취소 결과를 다시 읽는다.
    let remaining = try store.loadFavorites()
    self.record(
      remaining.isEmpty && button.accessibilityLabel == "즐겨찾기에 저장"
        && !messages.contains("즐겨찾기에 추가했어요")
        && messages.filter { $0 == "즐겨찾기에서 삭제했어요" }.count == 1,
      "연속 취소 시 저장 해제와 최신 안내 한 개 유지"
    )
  }

  /// 스택의 본문과 태그를 읽는 순서로 수집한다.
  ///
  /// - Parameter view: 각 영역을 구성하는 뷰다.
  /// - Returns: 실제 레이블에 표시하는 문구다.
  private func labels(in view: UIView) -> [String] {
    if let label = view as? UILabel {
      return [label.text ?? ""]
    }
    return view.subviews.flatMap { self.labels(in: $0) }
  }

  /// 시뮬레이터에서 설명 끝까지 스크롤할 수 있는지 검증하고 화면을 기록한다.
  ///
  /// - Parameters:
  ///   - screen: 표시 중인 추천 상세다.
  ///   - id: 화면 파일명에 사용할 사례 이름이다.
  /// - Throws: 파일 저장에 실패하면 오류를 전달한다.
  private func capture(_ screen: UIViewController, id: String) throws {
    screen.view.layoutIfNeeded()
    guard
      let scroll = screen.view.subviews.compactMap({ $0 as? UIScrollView }).first
    else {
      throw CocoaError(.fileReadUnknown)
    }

    self.record(scroll.contentSize.height > scroll.bounds.height, "\(id) 세로 스크롤")
    /// 상세 설명이 보이는 위치로 이동한다.
    let key = id.hasPrefix("reason-") ? "reasonCard" : "noticeLabel"
    /// 이미지 상단에서부터 비교할 기준 뷰다.
    let reason = screen.value(forKey: key) as! UIView
    scroll.contentOffset.y = max(0, reason.convert(reason.bounds, to: scroll).minY - 145)
    if id == "large" {
      scroll.contentOffset.y = scroll.contentSize.height - scroll.bounds.height
    }

    /// 이미지 검사에 사용할 화면이다.
    let image = UIGraphicsImageRenderer(bounds: screen.view.bounds).image { _ in
      screen.view.drawHierarchy(in: screen.view.bounds, afterScreenUpdates: true)
    }

    try image.pngData()?.write(to: URL.documentsDirectory.appending(path: id + ".png"))
  }
}
