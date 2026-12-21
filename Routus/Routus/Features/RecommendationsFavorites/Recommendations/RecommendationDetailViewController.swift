import UIKit

/// 선택한 장소의 상세 정보와 추천 코멘트 및 도보 경로를 표시한다.
final class RecommendationDetailViewController: UIViewController {
  /// 상세를 닫으면 함께 취소할 출발지 확인 작업이다.
  let originRequest = WalkingOriginRequest()
  /// 현재 탭에서 길찾기 진입과 안내 시작을 준비하는 객체다.
  weak var walkingCoordinator: MainMapCoordinator?
  /// 지도와 공유하는 위치 서비스다.
  var originService: LocationService?
  /// 길찾기 진입 전까지 상세에서 보관하는 지도다.
  var preparedWalkingMap: MapDisplaying?

  /// 일반 가격과 추천 비용의 중복 표시를 방지한다.
  @IBOutlet private weak var priceRow: UIStackView!
  /// 도보와 현장 시간을 구분한다.
  @IBOutlet private weak var breakdownLabel: UILabel!
  /// 세 시각을 같은 너비로 표시한다.
  @IBOutlet private weak var timelineRow: UIStackView!
  /// 출발 예정 시각을 표시한다.
  @IBOutlet private weak var departureLabel: UILabel!
  /// 도착 예정 시각을 표시한다.
  @IBOutlet private weak var arrivalLabel: UILabel!
  /// 활동 종료 시각을 표시한다.
  @IBOutlet private weak var endLabel: UILabel!
  /// 남은 예산이나 초과액을 표시한다.
  @IBOutlet private weak var balanceLabel: UILabel!
  /// 예상 종료 시각과 여유를 표시하고 세부 일정을 여닫는다.
  @IBOutlet private weak var scheduleButton: UIButton!
  /// 평점과 함께 표시하는 별이다.
  @IBOutlet private weak var ratingStar: UIImageView!
  /// 주소가 있는 경우에만 표시하는 행이다.
  @IBOutlet private weak var addressRow: UIStackView!
  /// 영업시간이 있는 경우에만 표시하는 행이다.
  @IBOutlet private weak var hoursRow: UIStackView!
  /// 영업 확인과 추정 기준을 표시한다.
  @IBOutlet private weak var noticeLabel: UILabel!
  /// 종료 알림 선택 단계로 진행한다.
  @IBOutlet private weak var decisionButton: UIButton!

  /// 시간 검증을 마친 장소와 결정 시각으로 설정 화면을 준비한다.
  var decisionCoordinator: ActivityDecisionCoordinator?

  /// 장소의 대표 사진을 표시한다.
  @IBOutlet private weak var photoView: PlaceDetailPhotoView!
  /// 추천 코멘트에 포함된 활동 이름을 표시한다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 추천한 장소의 이름을 상세 제목으로 표시한다.
  @IBOutlet private weak var placeLabel: UILabel!
  /// 장소의 평점과 리뷰 수를 표시한다.
  @IBOutlet private weak var ratingLabel: UILabel!
  /// 장소 분류 이름을 표시한다.
  @IBOutlet private weak var categoryLabel: UILabel!
  /// 장소 분류를 감싸는 배경이다.
  @IBOutlet private weak var categoryPill: UIView!
  /// 서버에서 받은 장소 소개를 표시한다.
  @IBOutlet private weak var summaryView: PlaceSummaryView!
  /// 장소의 주소를 표시한다.
  @IBOutlet private weak var addressLabel: UILabel!
  /// 장소의 영업시간을 표시한다.
  @IBOutlet private weak var openingHoursLabel: UILabel!
  /// 장소의 1인 가격을 표시한다.
  @IBOutlet private weak var priceLabel: UILabel!
  /// 검색 기준점에서 장소까지의 직선거리를 표시한다.
  @IBOutlet private weak var distanceLabel: UILabel!
  /// 직선거리가 제공될 때 표시하는 방문 정보 행이다.
  @IBOutlet private weak var distanceRow: UIStackView!
  /// 추천 이유를 담는 카드다.
  @IBOutlet private weak var reasonCard: UIView!
  /// 추천 코멘트 카드의 제목을 표시한다.
  @IBOutlet private weak var reasonTitleLabel: UILabel!
  /// 배경을 유지하고 제목과 활동명, 본문만 함께 전환한다.
  @IBOutlet private weak var reasonContent: UIStackView!
  /// 활동명이 표시되는 경우에만 자리를 확보한다.
  @IBOutlet private weak var activityPlaceholder: UIView!
  /// 카드의 자리 표시를 글자 크기에 맞춘다.
  @IBOutlet private weak var reasonLineHeight: NSLayoutConstraint!
  /// 상세 응답을 기다리는 동안 제목과 활동명, 본문을 대신한다.
  @IBOutlet private weak var reasonPlaceholder: UIStackView!
  /// 설명이 교체될 때 아래 정보가 밀리지 않도록 두 줄의 공간을 확보한다.
  @IBOutlet private weak var reasonMinimumHeight: NSLayoutConstraint!
  /// 추천 활동을 제안한 이유를 표시한다.
  @IBOutlet private weak var reasonLabel: UILabel!
  /// 설명을 기다리는 동안에만 자리 표시선을 보여 준다.
  @IBOutlet private weak var loadingView: UIStackView!
  /// 일시 실패 문구와 재시도 버튼을 함께 관리한다.
  @IBOutlet private weak var failureView: UIStackView!
  /// 설명 전체가 없는 경우 구분선과 여백도 함께 접는다.
  @IBOutlet private weak var sectionsStack: UIStackView!
  /// 태그 줄바꿈을 마지막으로 계산한 너비다.
  private var tagWidth: CGFloat = 0
  /// 화면 폭이 달라져도 원래 순서대로 다시 배치할 키워드다.
  private var tags: [String] = []
  /// 현장 활동 단계와 소요 시간을 표시한다.
  @IBOutlet private weak var stepsStack: UIStackView!
  /// 동의한 취향과의 연결을 표시한다.
  @IBOutlet private weak var tasteLabel: UILabel!
  /// 선택한 활동의 장단점을 표시한다.
  @IBOutlet private weak var comparisonStack: UIStackView!
  /// 여러 줄로 표시할 수 있는 핵심 단어다.
  @IBOutlet private weak var keywordsStack: UIStackView!
  /// 예상 소요 시간을 표시한다.
  @IBOutlet private weak var durationLabel: UILabel!
  /// 예상 1인 비용을 표시한다.
  @IBOutlet private weak var costLabel: UILabel!
  /// 시간을 제공할 때 표시하는 행이다.
  @IBOutlet private weak var durationRow: UIStackView!
  /// 비용을 제공할 때 표시하는 행이다.
  @IBOutlet private weak var costRow: UIStackView!
  /// 이전 화면으로 돌아가는 버튼이다.
  @IBOutlet private weak var backButton: UIButton!
  /// 즐겨찾기 저장 상태를 전환하는 버튼이다.
  @IBOutlet private weak var favoriteButton: PlaceDetailHeaderButton!
  /// 도보 길찾기 시작을 요청하는 버튼이다.
  @IBOutlet private weak var walkingButton: UIButton!
  /// 미니 지도만 다시 불러오는 버튼이다.
  @IBOutlet private weak var mapRetryButton: UIButton!
  /// 장소와 경로 미리보기를 표시하는 지도다.
  @IBOutlet private weak var mapContainerView: UIView!
  /// 샘플 경로와 조회된 도보 경로를 구분해 안내한다.
  @IBOutlet private weak var routeCaption: UILabel!

  /// 추천 상세에 표시할 장소와 저장 상태를 제공한다.
  var viewModel: RecommendationDetailViewModel?
  /// 독립 미리보기에서 길찾기 대신 기존 안내를 표시한다.
  var onPreviewWalkingRoute: ((Place) -> Void)?
  /// 미리보기 경로의 출발 좌표다.
  var previewRouteOrigin: Coordinate?
  /// 도보 경로 응답을 기다리는 작업이다.
  private var routeTask: Task<Void, Never>?
  /// 첫 표시와 재시도에서 같은 환경으로 지도 엔진을 생성한다.
  var makeMapDisplay: () -> MapDisplaying = { AppDependencies.makeDefaultMapDisplay() }
  /// 추천 상세의 카카오 지도 표시를 맡는다.
  private lazy var mapDisplay = self.makeMapDisplay()
  /// 엔진에서 응답이 없을 때도 재시도할 수 있도록 표시 중에만 기다린다.
  private var mapTimeout: Task<Void, Never>?
  /// 미니 지도가 화면 안에 들어오는지 확인할 상세 스크롤 영역이다.
  @IBOutlet private weak var detailScrollView: UIScrollView!
  /// 첫 표시 이후에는 같은 지도 엔진을 재사용한다.
  private var hasAttachedMiniMap = false
  /// 지도를 다시 보여 줄 때 준비 대기를 재개할지 나타낸다.
  private var isWaitingForMap = false
  /// 재시도할 때 경로를 다시 요청하지 않고 마지막으로 표시한 좌표를 복원한다.
  private var previewPoints: [Coordinate]?
  /// 독립 미리보기에서 사용할 AWS 도보 경로 서비스다.
  private let previewRouteService: WalkingRouteService = URLSessionRouteService()

  /// 즐겨찾기 변경 결과를 표시하는 안내다.
  private let favoriteToast = FavoriteToast()

  /// 추천 상세 정보를 표시하고 사진과 경로를 불러온다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureAppearance()
    guard let viewModel = self.viewModel else { return }

    self.renderPlaceInformation(viewModel.place)
    self.activityLabel.text = viewModel.title
    self.activityPlaceholder.isHidden = viewModel.title.isEmpty
      || viewModel.place.name == viewModel.title
    self.reasonCard.isHidden = viewModel.place.recommendation == nil
    self.loadingView.isAccessibilityElement = true
    self.loadingView.accessibilityLabel = "추천 상세 설명을 불러오는 중이에요."
    self.reasonPlaceholder.accessibilityElementsHidden = true
    (self.loadingView.arrangedSubviews + self.reasonPlaceholder.arrangedSubviews).forEach { view in
      view.layer.cornerRadius = 7
      view.layer.cornerCurve = .continuous
    }
    self.reasonTitleLabel.accessibilityTraits.insert(.header)
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.updateLoadingPulse),
      name: UIAccessibility.reduceMotionStatusDidChangeNotification,
      object: nil
    )
    viewModel.explanation?.onChange = { [weak self] state in
      self?.renderExplanation(state)
    }
    self.renderExplanation(viewModel.explanation?.state ?? .basic, preparing: true)
    self.priceRow.isHidden = viewModel.place.recommendation != nil
    self.costLabel.text = viewModel.cost
    self.balanceLabel.text = viewModel.balance
    self.costRow.isHidden = viewModel.place.recommendation == nil
    self.decisionButton.isHidden = self.decisionCoordinator == nil || viewModel.context == nil
      || viewModel.place.recommendation == nil
    if !self.decisionButton.isHidden {
      /// 활동 결정이 가능한 경우 길찾기는 보조 동작으로 표시한다.
      var walking = UIButton.Configuration.glass()
      walking.title = self.walkingButton.configuration?.title
      walking.image = self.walkingButton.configuration?.image
      walking.imagePadding = 8
      self.walkingButton.configuration = walking
    }
    self.walkingButton.isEnabled =
      self.walkingCoordinator != nil || self.onPreviewWalkingRoute != nil
    self.favoriteButton.showFavorite(isSaved: (try? viewModel.isSaved()) ?? false)
    self.photoView.configure(
      name: viewModel.place.name,
      category: viewModel.place.category,
      url: viewModel.place.details?.imageURL
    )
  }

  /// 상단 이유와 하단 설명을 함께 표시하고 실패하면 목록의 짧은 이유를 복원한다.
  ///
  /// - Parameters:
  ///   - state: 현재 추천에 연결된 설명 상태다.
  ///   - preparing: 화면 전환 중 아직 설명 요청을 시작하기 전인지 나타낸다.
  private func renderExplanation(_ state: RecommendationDetailState, preparing: Bool = false) {
    guard let model = self.viewModel else { return }

    /// 실제 대기 화면을 본 경우에만 전환하고 캐시 응답은 즉시 표시한다.
    let wasLoading = !self.loadingView.isHidden
    /// 동의 철회나 만료 시 생성된 설명을 즉시 제거한다.
    let detail: RecommendationDetail?
    if case .loaded(let value) = state {
      detail = value
    } else {
      detail = nil
    }

    /// 화면 전환 중에도 짧은 문구가 잠깐 노출되지 않도록 두 영역을 함께 준비한다.
    let pending = state == .loading
      || (preparing && state == .basic && model.explanation != nil)

    /// 화면 전환이나 동작 줄이기 설정에서는 애니메이션을 생략한다.
    let animate = wasLoading && detail != nil && self.view.window != nil
      && !UIAccessibility.isReduceMotionEnabled

    self.reasonTitleLabel.isHidden = pending
    self.activityLabel.isHidden = pending || self.activityPlaceholder.isHidden
    self.reasonTitleLabel.text = pending || detail != nil || !model.reason.isEmpty
      ? "지금 추천하는 이유" : "추천 활동"
    self.reasonLabel.text = pending ? nil : (detail?.reason ?? model.reason)
    self.reasonLabel.isHidden = self.reasonLabel.text?.isEmpty != false
    self.reasonPlaceholder.isHidden = !pending
    self.loadingView.isHidden = !pending
    self.updateLoadingPulse()
    self.failureView.isHidden = state != .retryable
    self.populateSections(detail.map { model.explanationText(for: $0) })
    self.reasonContent.alpha = animate ? 0 : 1
    self.sectionsStack.alpha = animate ? 0 : 1
    if animate {
      // 새 설명의 줄바꿈과 높이는 먼저 확정하고 두 영역의 투명도만 바꾼다.
      UIView.performWithoutAnimation {
        self.view.layoutIfNeeded()
      }
      UIView.animate(
        withDuration: 0.24,
        delay: 0,
        options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
      ) {
        self.reasonContent.alpha = 1
        self.sectionsStack.alpha = 1
      }
    }
    if state == .expired {
      self.stopDecision()
      self.renderPlan(at: Date())
    }
  }

  /// 두 설명 영역의 밝기를 같은 주기로 바꾸고 동작 줄이기에서는 정지한다.
  @objc private func updateLoadingPulse() {
    /// 화면 전환이 끝나도 이미 진행 중인 밝기 변화는 이어 간다.
    let layers = [self.reasonPlaceholder.layer, self.loadingView.layer]
    guard
      !self.loadingView.isHidden,
      !UIAccessibility.isReduceMotionEnabled
    else {
      layers.forEach { $0.removeAnimation(forKey: "explanationPulse") }
      return
    }
    guard
      layers.allSatisfy({ $0.animation(forKey: "explanationPulse") == nil })
    else {
      return
    }

    /// 한 트랜잭션에서 두 레이어에 같은 밝기 변화를 적용한다.
    let pulse = CABasicAnimation(keyPath: "opacity")
    pulse.fromValue = 1
    pulse.toValue = 0.55
    pulse.duration = 0.9
    pulse.autoreverses = true
    pulse.repeatCount = .infinity
    pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    layers.forEach { $0.add(pulse, forKey: "explanationPulse") }
  }

  /// 화면 너비가 변경되면 설명 키워드의 줄바꿈을 갱신한다.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    self.layoutTags()
  }

  /// 사용자의 글자 크기에 맞춰 상세 이유가 들어올 공간을 확보한다.
  override func viewWillLayoutSubviews() {
    super.viewWillLayoutSubviews()
    /// 본문 두 줄에 해당하는 최소 높이다.
    let height = ceil(self.reasonLabel.font.lineHeight * 2)
    self.reasonMinimumHeight.constant = self.viewModel?.explanation == nil ? 0 : height
    /// 제목과 활동명을 포함해 응답 전후 카드 높이를 맞춘다.
    let activityHeight = self.activityPlaceholder.isHidden ? 0 : self.activityLabel.font.lineHeight
    /// 본문 두 줄과 제목 외에 활동명을 표시할지 반영한 줄 수다.
    let lines: CGFloat = self.activityPlaceholder.isHidden ? 3 : 4

    /// 실제 문구와 자리 표시의 줄 간격 차이를 보정한다.
    let spacing = self.reasonContent.spacing * (lines - 2)
      - self.reasonPlaceholder.spacing * (lines - 1)

    self.reasonLineHeight.constant = (self.reasonTitleLabel.font.lineHeight + activityHeight
      + height + spacing) / lines
  }

  /// 기존 추천 목록을 유지하고 실패한 설명만 다시 요청한다.
  @IBAction private func retryExplanation() {
    self.viewModel?.explanation?.retry()
  }

  /// 예상 일정 요약을 눌러 이동 내역과 잔액을 펼치거나 접는다.
  @IBAction private func toggleSchedule() {
    self.scheduleButton.isSelected.toggle()
    self.updateScheduleVisibility()
  }

  /// 일정이 없으면 예산 정보는 비용 행 아래에 그대로 표시한다.
  private func updateScheduleVisibility() {
    /// 세부 내역을 표시할 수 있는 일정이 있고 사용자가 펼친 상태다.
    let expanded = !self.scheduleButton.isHidden && self.scheduleButton.isSelected
    self.timelineRow.isHidden = !expanded
    self.breakdownLabel.isHidden = !expanded
    self.balanceLabel.isHidden = self.balanceLabel.text == nil
      || (!expanded && !self.scheduleButton.isHidden)
    self.scheduleButton.configuration?.background.backgroundColor =
      expanded ? UIColor(named: "CardLightGreen") : .clear
    self.scheduleButton.configuration?.image = UIImage(
      systemName: expanded ? "chevron.up" : "chevron.down"
    )
    self.scheduleButton.accessibilityHint = expanded ? "세부 일정 접기" : "세부 일정 펼치기"
    self.timelineRow.axis = self.traitCollection.preferredContentSizeCategory
      .isAccessibilityCategory ? .vertical : .horizontal
  }

  /// 화면 진입과 복귀 시 현재 출발 가능한 일정을 다시 확인한다.
  ///
  /// - Parameter date: 일정을 계산할 공통 기준 시각이다.
  private func refreshPlan(at date: Date) {
    self.viewModel?.explanation?.refresh()
    self.renderPlan(at: date)
  }

  /// 서버에서 만료된 활동은 기기의 예상 시간이 남아 있어도 결정할 수 없다.
  ///
  /// - Parameter date: 일정을 확인할 시각이다.
  private func renderPlan(at date: Date) {
    guard let model = self.viewModel else { return }

    /// 현재 출발해도 가능한 일정이며 검증에 실패하면 nil이다.
    let schedule = model.explanation?.state == .expired
      ? nil : model.context?.schedule(model.place, date)

    self.durationLabel.text = model.duration(for: schedule)
    self.durationRow.isHidden = self.durationLabel.text == nil
    /// 같은 일정에서 계산한 시간 정보를 각 열에 표시한다.
    let timeline = schedule.map { model.timeline(for: $0) }
    self.breakdownLabel.text = timeline?.breakdown
    self.departureLabel.text = timeline?.departure
    self.arrivalLabel.text = timeline?.arrival
    self.endLabel.text = timeline?.end
    self.scheduleButton.isHidden = timeline == nil
    if let timeline {
      self.scheduleButton.configuration?.title = "\(timeline.end) 종료 예정 · \(timeline.margin)"
      self.scheduleButton.configuration?.titleLineBreakMode = .byWordWrapping
    }
    self.updateScheduleVisibility()
    self.decisionButton.isEnabled = schedule != nil && self.decisionTask == nil
    /// 확인되지 않은 정보와 미리보기 전용 예시를 구분한다.
    var notes = [String]()
    if schedule != nil {
      /// 위치를 추정한 경우에만 기준 지역을 함께 안내한다.
      let basis = model.context?.previewNote
        ?? (schedule?.isEstimated == true ? "선택 지역 기준" : nil)

      notes.append([basis, "복귀·대기 시간은 포함되지 않아요."].compactMap { $0 }.joined(separator: " · "))
    } else if model.context != nil {
      notes.append("현재 가능한 일정이 없어요. 더 짧은 활동을 찾아보세요.")
    }
    if model.context?.hoursVerified != true {
      notes.append("방문 전 영업시간을 확인해 주세요.")
    }
    self.noticeLabel.text = notes.joined(separator: "\n")
    self.noticeLabel.superview?.isHidden = notes.isEmpty
  }

  /// 실제 앱에서만 사용하며 독립 미리보기에서는 기존 예시 일정을 사용한다.
  var activityValidator: ActivityRouteValidator?
  /// 중복 결정과 상세 이탈 후 설정 화면 전환을 막는다.
  private var decisionTask: Task<Void, Never>?

  /// 버튼을 누른 시각을 고정하고 검증이 끝난 뒤 설정으로 이동한다.
  @IBAction private func decideActivity() {
    guard self.decisionTask == nil, let model = self.viewModel else { return }

    /// 결정 후 경로 응답을 기다린 시간은 저장 직전에 별도로 검증한다.
    let now = Date()
    model.explanation?.refresh()
    guard
      model.explanation?.state != .expired,
      let schedule = model.context?.schedule(model.place, now)
    else {
      self.refreshPlan(at: now)
      self.showRoutusMessage("시간이 부족해요. 더 짧은 활동을 찾아보세요.")
      return
    }
    guard
      let validator = self.activityValidator
    else {
      self.openReminder(schedule)
      return
    }

    self.decisionButton.isEnabled = false
    self.decisionButton.configuration?.showsActivityIndicator = true
    self.decisionTask = Task { [weak self] in
      do {
        /// 위치 확인 실패와 추천 자체의 만료를 구분한다.
        let result = try await validator.validate(
          place: model.place,
          searchCenter: schedule.origin,
          deadline: schedule.deadline
        )

        try Task.checkCancellation()

        guard let self, self.viewIfLoaded?.window != nil else { return }

        self.stopDecision()
        switch result {
        case .verified(let plan):
          self.confirmPlan(plan, at: now)
        case .requiresConfirmation(let failure, let estimate):
          self.offerEstimate(estimate, failure: failure, at: now)
        case .requiresNewRecommendation:
          self.showRoutusMessage("활동 정보를 확인할 수 없어요. 다시 추천받아 주세요.")
        }
      } catch {
        guard !Task.isCancelled else { return }

        self?.stopDecision()
        self?.showRoutusMessage("도보 시간을 확인하지 못했어요. 다시 시도해 주세요.")
      }
    }
  }

  /// 경로 확인을 중단하고 만료되지 않은 경우에만 결정 버튼을 복원한다.
  private func stopDecision() {
    self.decisionTask?.cancel()
    self.decisionTask = nil
    self.decisionButton.configuration?.showsActivityIndicator = false
    self.decisionButton.isEnabled = self.viewModel?.explanation?.state != .expired
  }

  /// 실제 위치나 경로가 없을 때만 검색 기준점 사용을 제안한다.
  ///
  /// - Parameters:
  ///   - plan: 추천에 포함된 예상 도보 일정이다.
  ///   - failure: 위치 확인 또는 도보 조회 실패 원인이다.
  ///   - date: 최초 결정 시각이다.
  private func offerEstimate(
    _ plan: ActivityRoutePlan,
    failure: ActivityRouteValidation.Failure,
    at date: Date
  ) {
    /// 실패한 단계에 따라 재시도 이유를 설명한다.
    let title: String = switch failure {
    case .location: "현재 위치를 확인하지 못했어요."
    case .route: "도보 경로를 확인하지 못했어요."
    }

    /// 추정 사용을 직접 선택해야만 설정 단계로 넘어간다.
    let alert = UIAlertController(
      title: title,
      message: "검색 기준점에서 예상한 도보 시간으로 저장할 수 있어요.",
      preferredStyle: .alert
    )

    alert.addAction(UIAlertAction(title: "다시 시도", style: .default) { [weak self] _ in
      self?.decideActivity()
    })
    alert.addAction(UIAlertAction(title: "예상 시간 사용", style: .default) { [weak self] _ in
      self?.confirmPlan(plan, at: date)
    })
    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    self.present(alert, animated: true)
  }

  /// 입장 범위와 마감을 모두 충족한 일정만 전달한다.
  ///
  /// - Parameters:
  ///   - plan: 확인한 출발지와 도보 시간이다.
  ///   - date: 결정 버튼을 누른 시각이다.
  private func confirmPlan(_ plan: ActivityRoutePlan, at date: Date) {
    /// 입장 가능 여부와 종료 예정 시각을 같은 기준으로 계산한다.
    let timing = plan.timing(departureAt: date)
    guard
      timing.isFeasible,
      plan.timing(departureAt: Date()).isFeasible
    else {
      self.showRoutusMessage("방문 가능 시간에 맞지 않아요. 조건을 바꾸거나 짧은 활동을 찾아보세요.")
      return
    }

    self.openReminder(.init(origin: plan.origin, estimated: plan.isEstimated, timing: timing))
  }

  /// 경로 조회나 예상 시간 선택 중 만료된 활동은 제외하고 설정 화면을 한 번만 연다.
  ///
  /// - Parameter schedule: 저장 직전까지 유지할 일정이다.
  private func openReminder(_ schedule: ActivityExecution.Schedule) {
    guard
      let model = self.viewModel,
      let coordinator = self.decisionCoordinator,
      self.presentedViewController == nil
    else {
      return
    }

    model.explanation?.refresh()
    guard model.explanation?.state != .expired else { return }

    do {
      try coordinator.start(place: model.place, at: schedule.departureAt, schedule: schedule)
      self.performSegue(withIdentifier: "SetActivityReminder", sender: self)
    } catch {
      self.showRoutusMessage("진행 중인 활동을 확인하지 못했어요.")
    }
  }

  /// 공통 장소 상세의 형식으로 서버에서 받은 장소 정보를 표시한다.
  ///
  /// - Parameter place: 추천 검색 응답에서 선택한 장소다.
  private func renderPlaceInformation(_ place: Place) {
    /// 공통 장소 상세의 평점·가격·거리 표시 형식을 제공한다.
    let details = PlaceDetailViewModel(
      place: PlaceDetail(place),
      distanceMeters: place.distanceMeters
    )

    self.placeLabel.lineBreakStrategy = [.hangulWordPriority, .pushOut]
    self.placeLabel.accessibilityTraits.insert(.header)
    self.placeLabel.text = place.name
    self.categoryLabel.text = place.category
    self.categoryPill.isHidden = place.category.isEmpty
    self.ratingLabel.text = details.ratingText
    /// 소개가 없는 추천 장소는 소개 영역을 비운다.
    let summary = details.displayText(place.details?.summary)
    self.summaryView.configure(text: summary == details.missingText ? nil : summary)
    self.addressLabel.text = details.displayText(place.details?.address)
    self.openingHoursLabel.text = details.displayText(place.details?.openingHoursText)
    self.ratingLabel.isHidden = details.ratingText == details.missingText
    self.ratingStar.isHidden = self.ratingLabel.isHidden
    self.addressRow.isHidden = self.addressLabel.text == details.missingText
    self.hoursRow.isHidden = self.openingHoursLabel.text == details.missingText
    self.priceLabel.text = details.priceText
    self.distanceLabel.text = details.distanceText
    self.distanceRow.isHidden = details.distanceText == nil
    self.ratingLabel.accessibilityLabel = "평점, \(details.ratingText)"
    self.addressLabel.accessibilityLabel = "주소, \(self.addressLabel.text ?? "")"
    self.openingHoursLabel.accessibilityLabel =
      "영업시간, \(self.openingHoursLabel.text ?? "")"
  }

  /// 내비게이션 바를 숨기고 허용된 기기에서 길찾기 출발지를 준비한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.refreshPlan(at: Date())
    self.prepareWalkingOrigin()
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

  /// 추천 상세 지도 렌더링을 시작하고 길찾기 엔진을 준비한다.
  ///
  /// - Parameter animated: 화면 표시 전환에 애니메이션을 사용할지 여부다.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard let place = self.viewModel?.place else { return }

    if self.hasAttachedMiniMap {
      self.prepareWalkingMap()
    } else {
      // 전환과 레이아웃을 마친 화면에 미니 지도를 먼저 연결한다.
      self.hasAttachedMiniMap = true
      self.attachMiniMap(for: place)
      if let origin = self.previewRouteOrigin {
        self.loadPreviewRoute(from: origin, to: place.coordinate)
      }
    }
    self.mapDisplay.setActive(true)
    self.waitForMiniMap()
  }

  /// 길찾기 전환이 시작되면 미니 지도를 멈추고 출발지 확인을 정리한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if self.navigationController?.topViewController is WalkingDirectionsViewController {
      self.mapTimeout?.cancel()
      self.mapDisplay.setActive(false)
    }
    self.stopDecision()
    self.cancelWalkingOrigin()
    if self.navigationController?.topViewController !== self,
      !(self.navigationController?.topViewController is WalkingDirectionsViewController) {
      self.navigationController?.setNavigationBarHidden(false, animated: animated)
    }
  }

  /// 상세가 닫히면 진행 중인 사진과 경로 요청을 취소한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    self.mapTimeout?.cancel()
    if self.hasAttachedMiniMap {
      self.mapDisplay.setActive(false)
    }
    if self.isMovingFromParent || self.isBeingDismissed {
      self.photoView.cancelLoading()
      self.routeTask?.cancel()
    }
  }

  /// 현재 표시 방식에 맞춰 상세를 닫는다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func backButtonDidTap(_ sender: UIButton) {
    if
      let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self
    {
      navigationController.popViewController(animated: true)
    } else {
      self.dismiss(animated: true)
    }
  }

  /// 현재 장소의 이름과 확인된 위치 정보를 공유한다.
  ///
  /// - Parameter sender: 공유 창을 여는 버튼이다.
  @IBAction private func sharePlace(_ sender: UIButton) {
    guard let viewModel = self.viewModel else { return }

    /// 현재 위치나 개인 추천 사유를 포함하지 않는 공유 정보다.
    let content = PlaceShareContent(
      name: viewModel.place.name,
      address: viewModel.place.details?.address,
      coordinate: viewModel.place.coordinate
    )

    MainMapCoordinator.presentPlaceShare(content, from: self, source: sender)
  }

  /// 즐겨찾기 변경에 성공하면 하트를 갱신하고 진동과 안내를 제공한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func favoriteButtonDidTap(_ sender: UIButton) {
    guard let viewModel = self.viewModel else { return }

    do {
      /// 저장소에서 반환한 변경 후 저장 상태다.
      let isSaved = try viewModel.toggleFavorite()
      self.favoriteButton.showFavorite(isSaved: isSaved)
      self.favoriteToast.show(saved: isSaved, in: self.view, feedbackView: sender)
    } catch {
      self.showRoutusMessage("즐겨찾기를 변경하지 못했어요")
    }
  }

  /// 추천 상세의 길찾기 버튼을 누르면 손을 떼기 전부터 실제 경로를 준비한다.
  @IBAction private func beginWalkingPress() {
    guard
      self.onPreviewWalkingRoute == nil,
      let place = self.viewModel?.place,
      let service = self.originService,
      let coordinator = self.walkingCoordinator
    else {
      return
    }

    self.originRequest.beginPress(using: service) { origin in
      coordinator.prepareWalkingPreview(WalkingRouteEntry(origin: origin, destination: place))
    }
  }

  /// 누른 손을 버튼 밖에서 떼거나 시스템이 터치를 취소하면 조회도 중단한다.
  @IBAction private func cancelWalkingPress() {
    self.originRequest.cancelPress()
  }

  /// 독립 미리보기는 그대로 유지하고 실제 길찾기는 출발지를 확인한 뒤 연다.
  @IBAction private func requestWalkingDirections() {
    guard let place = self.viewModel?.place else { return }

    if let preview = self.onPreviewWalkingRoute {
      preview(place)
      return
    }
    self.walkingCoordinator?.startWalkingRoute(to: place)
  }

  /// 종료 알림 설정 또는 길찾기 화면에 필요한 입력을 전달한다.
  ///
  /// - Parameters:
  ///   - segue: 길찾기 화면으로의 전환이다.
  ///   - sender: 위치 확인을 마친 공통 진입 정보다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    if let screen = segue.destination as? ActivityDecisionViewController {
      self.decisionCoordinator?.prepare(screen)
      return
    }
    guard
      segue.identifier == self.walkingSegueID,
      let editor = segue.destination as? WalkingDirectionsViewController,
      let preview = sender as? WalkingRoutePreview
    else {
      return
    }

    self.walkingCoordinator?.configureWalkingDirections(
      editor,
      preview: preview,
      map: self.takeWalkingMap(),
      from: self.navigationController
    )
  }

  /// 카드와 미니맵 및 버튼의 모양을 설정한다.
  private func configureAppearance() {
    self.reasonCard.layer.cornerRadius = 12
    self.tasteLabel.superview?.layer.cornerRadius = 14
    self.tasteLabel.lineBreakStrategy = .hangulWordPriority
    self.reasonLabel.lineBreakStrategy = .hangulWordPriority
    self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
      (screen: RecommendationDetailViewController, _: UITraitCollection) in
      guard
        let model = screen.viewModel,
        case .loaded(let detail) = model.explanation?.state
      else {
        return
      }

      screen.populateSections(model.explanationText(for: detail))
    }
    self.categoryPill.layer.cornerRadius = 9

    self.backButton.accessibilityLabel = "뒤로"
  }

  /// 미니 지도 오류를 전달받도록 연결하고 선택한 장소를 표시한다.
  ///
  /// - Parameter place: 지도에 표시할 추천 장소다.
  private func attachMiniMap(for place: Place) {
    self.isWaitingForMap = true
    self.mapDisplay.delegate = self
    self.mapDisplay.attach(to: self.mapContainerView)
    self.showLocation(place)
  }

  /// 15초 동안 지도 준비 응답이 없으면 재시도를 제공한다.
  private func waitForMiniMap() {
    self.mapTimeout?.cancel()
    guard self.isWaitingForMap else { return }

    self.mapTimeout = Task { [weak self] in
      // 대기 취소는 아래에서 작업 상태를 확인해 처리한다.
      try? await Task.sleep(for: .seconds(15))

      guard !Task.isCancelled else { return }

      self?.showMapRetry()
    }
  }

  /// 실패한 지도를 가리고 현재 화면에서 다시 요청할 수 있도록 한다.
  private func showMapRetry() {
    self.mapTimeout?.cancel()
    self.isWaitingForMap = false
    self.mapContainerView.isHidden = true
    self.routeCaption.isHidden = true
    self.mapRetryButton.isHidden = false
  }

  /// 실패한 지도만 교체하고 기존 도보 경로가 있으면 그대로 다시 그린다.
  @IBAction private func retryMiniMap() {
    guard !self.mapRetryButton.isHidden, let place = self.viewModel?.place else { return }

    self.mapRetryButton.isHidden = true
    self.mapDisplay.delegate = nil
    self.mapDisplay.setActive(false)
    self.mapContainerView.subviews.forEach { $0.removeFromSuperview() }
    self.mapContainerView.isHidden = false
    self.mapDisplay = self.makeMapDisplay()
    self.attachMiniMap(for: place)
    if let origin = self.previewRouteOrigin, let points = self.previewPoints {
      self.drawPreview(from: origin, to: place.coordinate, points: points)
    }
    self.mapDisplay.setActive(true)
    self.waitForMiniMap()
  }

  /// 샘플 경로를 먼저 표시하고 도보 경로를 조회한다.
  ///
  /// 조회에 성공하면 샘플 선을 실제 경로로 교체한다.
  ///
  /// - Parameters:
  ///   - origin: 경로의 출발 좌표.
  ///   - destination: 경로의 도착 좌표.
  private func loadPreviewRoute(from origin: Coordinate, to destination: Coordinate) {
    /// 미리보기 경로가 꺾이는 지점의 경도다.
    let middle = origin.longitude + (destination.longitude - origin.longitude) * 0.45

    /// 미리보기에서 사용할 샘플 좌표다.
    let sample = [
      origin,
      Coordinate(latitude: origin.latitude, longitude: middle),
      Coordinate(latitude: destination.latitude, longitude: middle),
      destination
    ]

    self.showRoute(from: origin, to: destination, points: sample, isSample: true)

    /// 미리보기에 실제 카카오 도보 경로를 제공하는 서비스다.
    let service = self.previewRouteService
    self.routeTask = Task { [weak self] in
      guard
        let route = try? await service.route(from: origin, to: destination),
        !Task.isCancelled
      else {
        return
      }

      self?.showRoute(from: origin, to: destination, points: route.coordinates, isSample: false)
    }
  }

  /// 카카오 지도에 미리보기 경로를 그리고 표시 범위를 맞춘다.
  ///
  /// - Parameters:
  ///   - origin: 출발 좌표다.
  ///   - destination: 도착 좌표다.
  ///   - points: 경로를 구성하는 좌표다.
  ///   - isSample: 예시 경로일 때 참이다.
  private func showRoute(
    from origin: Coordinate,
    to destination: Coordinate,
    points: [Coordinate],
    isSample: Bool
  ) {
    self.previewPoints = points
    self.drawPreview(from: origin, to: destination, points: points)
    self.routeCaption.text = isSample ? "샘플 경로 미리보기" : "도보 경로 미리보기"
    self.routeCaption.isHidden = !self.mapRetryButton.isHidden
  }

  /// 조회된 경로를 현재 지도 크기에 맞춰 그린다.
  ///
  /// - Parameters:
  ///   - origin: 도보 경로의 출발 좌표다.
  ///   - destination: 추천 장소 좌표다.
  ///   - points: 표시할 경로의 좌표 목록이다.
  private func drawPreview(
    from origin: Coordinate,
    to destination: Coordinate,
    points: [Coordinate]
  ) {
    /// 지도에서 표시할 도보 경로의 선과 양쪽 끝점이다.
    let path = MapRoutePath(origin: origin, destination: destination, points: points)
    self.mapDisplay.apply(MapContent(route: path))
    self.view.layoutIfNeeded()
    self.mapDisplay.fit(WalkingViewport(
      origin: origin,
      destination: destination,
      points: points,
      size: self.mapContainerView.bounds.size,
      top: 12,
      bottom: 18,
      side: 24
    ))
  }

  /// 장소의 위치에 핀을 추가하고 지도의 중심을 맞춘다.
  ///
  /// - Parameter place: 화면에 표시하거나 저장할 장소다.
  private func showLocation(_ place: Place) {
    /// 추천 장소의 좌표와 카테고리를 표시하는 마커다.
    let marker = MapMarker(place: place, isSelected: true)
    self.mapDisplay.moveCamera(
      to: MapCamera(center: place.coordinate, zoomLevel: MapCamera.defaultZoomLevel),
      animated: false
    )
    self.mapDisplay.apply(MapContent(markers: [marker]))
    self.mapContainerView.accessibilityLabel = "\(place.name) 위치"
  }
}

/// 추천 상세의 미니 지도는 표시 상태만 반영하고 지도 조작은 받지 않는다.
extension RecommendationDetailViewController: MapDisplayingDelegate {
  /// 미니 지도가 준비되면 오류 안내를 제거하고 길찾기 지도를 준비한다.
  ///
  /// - Parameter map: 준비를 마친 지도다.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying) {
    guard map === self.mapDisplay else { return }

    self.mapTimeout?.cancel()
    self.isWaitingForMap = false
    self.mapRetryButton.isHidden = true
    self.mapContainerView.isHidden = false
    self.routeCaption.isHidden = self.previewPoints == nil
    if self.view.window != nil {
      self.refreshVisibleMiniMap()
      self.prepareWalkingMap()
    }
  }

  /// 실패한 지도만 가리고 다시 불러오기 버튼을 제공한다.
  ///
  /// - Parameters:
  ///   - map: 오류를 전달한 지도다.
  ///   - message: 화면에 노출하지 않는 SDK 진단 문구다.
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String) {
    guard map === self.mapDisplay else { return }

    self.showMapRetry()
  }

  /// 미니 지도에서는 장소를 다시 선택하지 않는다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도다.
  ///   - id: 선택된 마커의 식별자다.
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String) {}

  /// 미니 지도에서는 빈 영역 탭을 처리하지 않는다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도다.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying) {}

  /// 미니 지도에서는 사용자 이동을 처리하지 않는다.
  ///
  /// - Parameter map: 이동을 시작한 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying) {}

  /// 미니 지도 이동으로 검색 기준을 변경하지 않는다.
  ///
  /// - Parameters:
  ///   - map: 이동을 마친 지도다.
  ///   - camera: 이동 이후의 지도 위치와 확대 수준이다.
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera) {}
}

/// 기능 화면에서 사용하는 안내 창을 제공한다.
extension UIViewController {
  /// 확인 버튼이 있는 안내 창을 표시한다.
  ///
  /// - Parameters:
  ///   - title: 화면에 표시할 제목.
  ///   - message: 제목과 함께 표시할 선택적 설명.
  func showRoutusMessage(_ title: String, message: String? = nil) {
    /// 사용자가 확인하고 닫을 안내 창이다.
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}

/// 길찾기 버튼에 출발지 확인 상태를 표시한다.
extension RecommendationDetailViewController: WalkingOriginPresenting {
  /// 출발지 확인 후 실행할 스토리보드 전환 식별자다.
  var walkingSegueID: String {
    return "ShowRecommendationWalkingDirections"
  }

  /// 현재 위치 확인 중 진행 표시를 붙일 버튼이다.
  var originButton: UIButton {
    return self.walkingButton
  }
}

/// 스토리보드에 배치한 설명 영역에 응답 개수만큼 행을 채운다.
private extension RecommendationDetailViewController {
  /// 동의나 후보 상태가 바뀌면 이전 내용을 제거하고 남은 영역만 표시한다.
  ///
  /// - Parameter text: 현재 선택에서 검증된 설명이다.
  func populateSections(_ text: RecommendationDetailViewModel.ExplanationText?) {
    self.sectionsStack.isHidden = text == nil
    self.stepsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    self.comparisonStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    self.stepsStack.superview?.isHidden = text?.steps.isEmpty != false
    self.comparisonStack.superview?.isHidden = text?.comparisons.isEmpty != false
    self.tasteLabel.text = text?.taste
    self.tasteLabel.superview?.isHidden = text?.taste.isEmpty != false
    self.tags = text?.keywords ?? []
    self.keywordsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    self.keywordsStack.isHidden = self.tags.isEmpty
    self.tagWidth = 0
    guard let text else { return }

    self.layoutTags()
    for (index, step) in text.steps.enumerated() {
      self.addStep(step, last: index == text.steps.count - 1)
    }
    for comparison in text.comparisons {
      /// 후보의 장단점을 같은 카드에 묶고 응답 순서를 유지한다.
      let card = UIStackView()
      card.axis = .vertical
      card.spacing = 10
      card.isLayoutMarginsRelativeArrangement = true
      card.directionalLayoutMargins = .init(top: 14, leading: 16, bottom: 14, trailing: 16)
      card.backgroundColor = UIColor(named: "RoutusCanvas")
      card.layer.cornerRadius = 16
      card.layer.cornerCurve = .continuous
      card.shouldGroupAccessibilityChildren = true
      /// 비교 대상이 바뀌는 지점을 음성 탐색에서도 구별한다.
      let heading = self.bodyLabel(comparison.name + " 대비", bold: true)
      heading.accessibilityTraits.insert(.header)
      card.addArrangedSubview(heading)
      card.addArrangedSubview(self.comparisonRow(comparison.item.advantage, positive: true))
      card.addArrangedSubview(self.comparisonRow(comparison.item.tradeoff, positive: false))
      self.comparisonStack.addArrangedSubview(card)
    }
  }

  /// 앱 글꼴과 글자 크기 설정을 반영한 여러 줄 본문을 만든다.
  ///
  /// - Parameters:
  ///   - text: 본문에 표시할 내용이다.
  ///   - bold: 시간과 비교 장소명을 강조할 때 사용한다.
  /// - Returns: 너비에 맞게 줄을 바꾸는 레이블이다.
  func bodyLabel(_ text: String, bold: Bool = false) -> UILabel {
    /// 스토리보드의 본문과 동일한 스타일이다.
    let label = UILabel()
    // 글자 크기 변경 시 행을 다시 만들어 측정과 표시 글꼴을 일치시킨다.
    label.font = AppFont.preferred(
      bold ? .headline : .subheadline,
      compatibleWith: self.traitCollection
    )
    label.textColor = UIColor(named: "RoutusText")
    label.numberOfLines = 0
    label.lineBreakStrategy = .hangulWordPriority
    label.text = text
    return label
  }

  /// 첫 줄의 점을 다음 단계까지 연결하고 큰 글자에서는 시간을 위로 옮긴다.
  ///
  /// - Parameters:
  ///   - step: 현장 활동 한 단계와 분 단위 시간이다.
  ///   - last: 마지막 단계이면 연결선을 생략한다.
  func addStep(_ step: RecommendationDetail.Step, last: Bool) {
    /// 선택한 단계의 소요 시간이다.
    let time = self.bodyLabel("\(step.minutes)분", bold: true)
    time.textColor = UIColor(named: "RoutusTint")
    time.setContentCompressionResistancePriority(.required, for: .horizontal)
    /// 글자 크기에 맞게 시간과 내용을 배치한다.
    let row = UIStackView(arrangedSubviews: [time, self.bodyLabel(step.text)])
    row.isLayoutMarginsRelativeArrangement = true
    row.directionalLayoutMargins = .init(top: 0, leading: 22, bottom: 0, trailing: 0)
    if self.traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
      row.axis = .vertical
      row.spacing = 4
    } else {
      row.alignment = .firstBaseline
      row.spacing = 10
      /// 세 자리 분까지 같은 열 너비를 사용한다.
      let width = ceil(("180분" as NSString).size(withAttributes: [.font: time.font!]).width)
      time.widthAnchor.constraint(equalToConstant: width).isActive = true
    }
    self.stepsStack.addArrangedSubview(row)
    /// 시간의 첫 줄에 맞춘 시작점이다.
    let dot = UIView()
    dot.backgroundColor = time.textColor
    dot.layer.cornerRadius = 4
    dot.translatesAutoresizingMaskIntoConstraints = false
    row.addSubview(dot)
    NSLayoutConstraint.activate([
      dot.widthAnchor.constraint(equalToConstant: 8),
      dot.heightAnchor.constraint(equalToConstant: 8),
      dot.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 5),
      dot.centerYAnchor.constraint(equalTo: time.centerYAnchor)
    ])
    guard !last else { return }

    /// 여러 줄 본문에서도 다음 단계의 점 바로 앞까지 이어지는 선이다.
    let line = UIView()
    line.backgroundColor = time.textColor.withAlphaComponent(0.32)
    line.translatesAutoresizingMaskIntoConstraints = false
    row.addSubview(line)
    NSLayoutConstraint.activate([
      line.widthAnchor.constraint(equalToConstant: 1),
      line.centerXAnchor.constraint(equalTo: dot.centerXAnchor),
      line.topAnchor.constraint(equalTo: dot.bottomAnchor, constant: 3),
      line.bottomAnchor.constraint(
        equalTo: row.bottomAnchor,
        constant: self.stepsStack.spacing + time.font.lineHeight / 2 - 7
      )
    ])
  }

  /// 선택한 장소의 장단점을 기호와 음성 안내로 구분한다.
  ///
  /// - Parameters:
  ///   - text: 비교 항목 한 줄의 내용이다.
  ///   - positive: 선택한 장소의 장점이면 참이다.
  /// - Returns: 비교 카드에 넣을 기호와 설명 행이다.
  func comparisonRow(_ text: String, positive: Bool) -> UIStackView {
    /// 색상 없이도 비교 방향을 구별하는 기호다.
    let icon = UIImageView(image: UIImage(systemName: positive ? "plus.circle" : "minus.circle"))
    icon.tintColor = UIColor(named: positive ? "RoutusTint" : "RoutusSecondaryText")
    icon.setContentCompressionResistancePriority(.required, for: .horizontal)
    icon.setContentHuggingPriority(.required, for: .horizontal)
    /// 음성 안내에서는 기호 대신 장단점을 읽는다.
    let row = UIStackView(arrangedSubviews: [icon, self.bodyLabel(text)])
    row.alignment = .top
    row.spacing = 8
    row.isAccessibilityElement = true
    row.accessibilityLabel = (positive ? "장점, " : "아쉬운 점, ") + text
    return row
  }

  /// 한 줄에 들어가는 태그를 묶고 화면보다 긴 태그는 내부에서 줄을 바꾼다.
  func layoutTags() {
    /// 현재 여백을 제외한 키워드 영역의 너비다.
    let width = self.keywordsStack.bounds.width
    guard !self.tags.isEmpty, width > 0, self.tagWidth != width else { return }

    self.tagWidth = width
    self.keywordsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    /// 현재 행의 태그와 여백이 차지하는 너비다.
    var used: CGFloat = 0
    /// 왼쪽부터 차례로 채워지는 태그 행이다.
    var row = UIStackView()
    /// 뷰에 삽입하기 전에도 화면의 글자 크기 설정으로 너비를 측정한다.
    let font = AppFont.preferred(.subheadline, compatibleWith: self.traitCollection)
    for tag in self.tags {
      /// 키워드는 누르는 버튼이 아닌 읽기 전용 본문이다.
      let label = self.bodyLabel(tag)
      label.textColor = UIColor(named: "RoutusTint")
      label.lineBreakMode = .byCharWrapping
      /// 좌우 여백을 포함한 한 줄 너비다.
      let size = ceil((tag as NSString).size(withAttributes: [.font: font]).width) + 24
      if used == 0 || used + size > width {
        row = UIStackView()
        row.spacing = 7
        self.keywordsStack.addArrangedSubview(row)
        used = 0
      }
      /// 연한 배경과 안쪽 여백을 제공하는 태그다.
      let pill = UIStackView(arrangedSubviews: [label])
      pill.isLayoutMarginsRelativeArrangement = true
      pill.directionalLayoutMargins = .init(top: 6, leading: 11, bottom: 6, trailing: 11)
      pill.backgroundColor = label.textColor.withAlphaComponent(0.10)
      pill.layer.cornerRadius = 13
      pill.widthAnchor.constraint(equalToConstant: min(size, width)).isActive = true
      row.addArrangedSubview(pill)
      used += size + 7
    }
  }
}

/// 스크롤로 미니 지도가 노출된 뒤 지도 배경을 다시 그린다.
extension RecommendationDetailViewController: UIScrollViewDelegate {
  /// 관성 스크롤이 끝나면 지도 표시를 갱신한다.
  ///
  /// - Parameter scrollView: 상세 화면의 스크롤 뷰다.
  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
    self.refreshVisibleMiniMap()
  }

  /// 관성 없이 스크롤을 마치면 지도 표시를 갱신한다.
  ///
  /// - Parameters:
  ///   - scrollView: 상세 화면의 스크롤 뷰다.
  ///   - decelerate: 관성 스크롤이 이어지는지 여부다.
  func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
    if !decelerate {
      self.refreshVisibleMiniMap()
    }
  }

  /// 접근성 이동 등으로 시작한 스크롤 애니메이션이 끝난 뒤에도 갱신한다.
  ///
  /// - Parameter scrollView: 상세 화면의 스크롤 뷰다.
  func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
    self.refreshVisibleMiniMap()
  }

  /// 화면에 들어온 지도만 다시 그린다.
  private func refreshVisibleMiniMap() {
    guard self.hasAttachedMiniMap, !self.mapContainerView.isHidden else { return }

    /// 스크롤 콘텐츠 좌표에서의 지도 영역이다.
    let rect = self.mapContainerView.convert(
      self.mapContainerView.bounds,
      to: self.detailScrollView
    )

    guard self.detailScrollView.bounds.intersects(rect) else { return }

    self.mapDisplay.refreshVisibleMap()
  }
}

/// 상세 화면에서 즐겨찾기 안내를 상단 버튼 아래에 배치한다.
extension RecommendationDetailViewController: ResultBannerPositioning {
  /// 사진 위에 고정된 즐겨찾기 버튼을 안내 위치의 기준으로 사용한다.
  var resultBannerReferenceView: UIView? {
    self.favoriteButton
  }
}
