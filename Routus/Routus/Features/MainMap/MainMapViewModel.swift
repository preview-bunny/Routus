import Foundation

/// 메인 지도의 검색·결과 시트·길찾기 상태를 한 곳에서 관리한다.
/// UIKit과 지도 SDK 객체 없이 Swift 값 타입으로 상태를 표현한다.
@MainActor
final class MainMapViewModel {
  // MARK: Dependencies

  /// 장소를 검색하는 서비스다.
  private let placeSearchService: PlaceSearchService
  /// 도보 경로를 조회하는 서비스다.
  private let walkingRouteService: WalkingRouteService

  // MARK: Output

  /// 상태가 바뀔 때마다 호출된다.
  var onChange: (() -> Void)?

  /// 검색어가 지역인지 확인하는 동안 이전 목록과 마커를 가린다.
  private var isResolvingKeyword = false
  /// 현재 검색 상태다.
  private(set) var searchState: SearchState = .idle
  /// 현재 도보 길찾기 상태다.
  private(set) var routeState: WalkingRouteState = .idle
  /// 경로 조회 실패 시 화면에 표시할 오류 문구다.
  private(set) var routeFailureMessage: String?
  /// 사용자가 직접 고른 검색 기준 지역. 없으면 현재 위치를 쓴다.
  private(set) var region: SearchRegion?
  /// 마지막으로 보낸 검색 요청이다.
  private(set) var lastRequest: PlaceSearchRequest?
  /// 마지막으로 적용한 추천 입력 화면의 선택값이다.
  var recommendationCriteria = RecommendationCriteria()
  /// 전송할 때마다 최신 동의 여부를 확인한다.
  var preferredTypes: (Date) -> [String]? = { _ in nil }
  /// 마감이 지나면 기존 조건 입력으로 돌아간다.
  var onActivitySearchExpired: (([String]?) -> Void)?
  /// 확인한 사용자의 현재 위치다.
  private(set) var userCoordinate: Coordinate?
  /// 안내 중 측정한 기기의 북쪽 기준 방향(라디안)이다.
  private(set) var guidanceHeading: Double?
  /// 결과 시트가 열려 있는지 나타낸다.
  private(set) var isSheetOpen = false
  /// 검색창과 탐색 버튼을 숨긴 지도만 보기 상태인지 나타낸다.
  private(set) var isChromeHidden = false
  /// 지도에서 선택한 장소 ID다.
  private(set) var selectedPlaceID: String?
  /// 결과 목록의 스크롤 위치. 시트를 접거나 상세에서 돌아와도 유지한다.
  var resultsScrollOffset: Double = 0
  /// 지도의 현재 중심과 확대 수준이다.
  private(set) var camera = MapCamera.default
  /// 화면이 한 번만 소비하는 지도 이동 요청이다.
  private(set) var pendingCameraTarget: MapCamera?
  /// 상세 화면으로 이동하기 직전에 보관한 탐색 상태다.
  private(set) var detailEntrySnapshot: MapBrowsingSnapshot?

  /// 탐색 화면의 복귀 위치와 구분해서 보관하는 안내 중 카메라다.
  private(set) var routeCamera: MapCamera?
  /// 경로 위의 진행률과 도착 상태다.
  private(set) var progress: WalkingRouteProgress?
  /// 안내 중 위치를 얻지 못했을 때 표시할 문구다.
  private(set) var trackingMessage: String?

  #if DEBUG
  /// 개발 빌드에서만 사용하는 도보 안내 측정 기록이다.
  var walkingDebug = WalkingDebugRecorder()
  #if targetEnvironment(simulator) || os(macOS)
  /// 실제 위치와 분리한 현재 모의 보행 상태다.
  private(set) var simulation: WalkingSimulation?
  /// 다음 위치를 전달하는 재생 작업이다.
  private var simulationTask: Task<Void, Never>?
  /// 안내 종료 후 복구할 모의 보행 직전 좌표다.
  private var originalLocation: Coordinate?
  #endif
  #endif

  // MARK: Private state

  /// 일회성 검색 위치와 별도로 안내 중에만 사용하는 위치 서비스다.
  private let tracker: WalkingLocationTracking
  /// 지도가 전경에 보이는 동안에만 위치를 수신한다.
  private var isMapActive = false

  /// 진행 중인 검색 작업이다.
  private var searchTask: Task<Void, Never>?
  /// 추천 대기 안내를 예약한 작업이다.
  private var waitTask: Task<Void, Never>?
  /// 추천 제출 후 표시 중인 안내 단계다.
  private(set) var waitStage: RecommendationWaitStage?
  /// 분 단위 상한이 있는 추천을 제출할 때 고정한 마감이다.
  private(set) var recommendationDeadline: Date?
  /// 마감에 도달하면 표시 중인 지도와 결과 시트를 갱신하는 작업이다.
  private var deadlineTask: Task<Void, Never>?
  /// 취소 시 복원할 지도, 추천 입력과 오류 문구다.
  private var searchReturn: (
    map: MapBrowsingSnapshot,
    criteria: RecommendationCriteria,
    error: String?
  )?
  /// 진행 중인 경로 조회 작업이다.
  private var routeTask: Task<Void, Never>?
  /// 검색 요청을 구분하는 번호. 최신 요청만 반영하는 데 쓴다.
  private(set) var searchGeneration = 0
  /// 경로 요청을 구분하는 번호. 종료 뒤 늦은 응답을 무시하는 데 쓴다.
  private var routeGeneration = 0
  /// 직전에 성공한 요청과 응답이다. 같은 지역에서 실패했을 때 이전 결과로 보여준다.
  private var lastSuccess: (
    request: PlaceSearchRequest,
    response: PlaceSearchResponse,
    criteria: RecommendationCriteria,
    session: RecommendationDetailSession?
  )? {
    willSet {
      self.showDetailExplanation(nil)
      self.lastSuccess?.session?.reset()
      self.hiddenDetailPlaceIDs = []
    }
  }
  /// 내비게이션 전환이 끝난 뒤에만 선택된 설명을 교체한다.
  private var activeExplanation: RecommendationDetailBinding?
  /// 기기에서 실제로 저장된 취향 반영 동의와 변경 알림을 제공한다.
  private var detailPreferences: FileActivityStore?
  /// 현재 지도에 연결한 저장소의 동의 변경만 관찰한다.
  private var preferenceObserver: NSObjectProtocol?
  /// 이번 검색에서 비교와 선택에서 제외할 장소다.
  private var hiddenDetailPlaceIDs: Set<String> = []
  /// 취소된 검색과 단순 복귀에는 마지막으로 성공한 세션을 유지한다.
  var detailSession: RecommendationDetailSession? { self.lastSuccess?.session }
  /// 마지막 추천 요청을 제출한 시각이며 응답의 활동 가능 여부를 이 시각으로 판정한다.
  private var recommendationSubmittedAt: Date?
  /// 현재 표시할 추천 결과 묶음이다. 결과 시트가 바꾼 상태는 `updateRecommendationPage`로 받는다.
  private(set) var recommendationPage = RecommendationResultsPage()

  /// 검색과 경로 서비스를 받아 ViewModel을 만든다.
  ///
  /// - Parameters:
  ///   - placeSearchService: 장소 검색 서비스.
  ///   - walkingRouteService: 도보 경로 조회 서비스.
  ///   - tracker: 안내 중 현재 좌표를 연속으로 전달하는 서비스다.
  init(
    placeSearchService: PlaceSearchService,
    walkingRouteService: WalkingRouteService,
    tracker: WalkingLocationTracking? = nil
  ) {
    self.tracker = tracker ?? WalkingLocationTracker()
    self.placeSearchService = placeSearchService
    self.walkingRouteService = walkingRouteService
  }

  /// 진행 중인 검색과 경로 작업을 취소한다.
  deinit {
    if let preferenceObserver {
      NotificationCenter.default.removeObserver(preferenceObserver)
    }
    self.searchTask?.cancel()
    self.waitTask?.cancel()
    self.deadlineTask?.cancel()
    self.routeTask?.cancel()
  }

  // MARK: Derived

  /// 길찾기가 진행 중인지 나타낸다.
  var isRouteActive: Bool {
    return self.routeState != .idle
  }

  /// 목록과 마커에 표시할 결과다. 활동 추천이 있으면 현재 묶음만 돌려준다.
  var places: [Place] {
    guard
      !self.hasExpiredRecommendation
    else {
      return []
    }

    return self.showsRecommendationPages
      ? self.recommendationPage.visiblePlaces
      : self.allPlaces
  }

  /// 서버가 이유 없이 선정한 활동도 일반 추천과 같은 상세 정보를 사용한다.
  private var hasRankedFallback: Bool {
    self.resultMode == .conditions
      && self.lastSuccess?.response.recommendationUnavailable == true
      && self.allPlaces.first?.recommendation?.activityID != nil
  }

  /// 이전 서버가 활동 없이 장소 목록만 반환해 안내가 필요한지 나타낸다.
  var isShowingRecommendationFallback: Bool {
    guard
      self.resultMode == .conditions,
      !self.hasRankedFallback
    else {
      return false
    }

    switch self.searchState {
    case let .results(_, response):
      return response.recommendationUnavailable
    case .failed(_, .some(_), _):
      return self.lastSuccess?.response.recommendationUnavailable == true
    default:
      return false
    }
  }

  /// 현재 표시 중인 응답이 저장 장소로 제한된 추천인지 확인한다.
  ///
  /// 새 요청이 진행되는 중에도 기존 목록에 적용했던 기준을 유지한다.
  var isSavedPlaceSearch: Bool {
    guard
      self.resultMode == .conditions,
      case let .conditions(_, _, _, preferences)? = self.lastSuccess?.request
    else {
      return false
    }

    return preferences?.includedPlaceIDs != nil
  }

  /// 현재 표시한 결과가 성공했을 때의 조건으로 상세 일정과 가격 비교를 준비한다.
  ///
  /// - Parameter place: 현재 추천 목록에서 선택한 장소다.
  /// - Returns: 전체 후보와 일정 판정 함수다. 기존 장소 검색에는 제공하지 않는다.
  func recommendationContext(for place: Place) -> RecommendationDetailViewModel.Context? {
    guard
      self.resultMode == .conditions,
      let success = self.lastSuccess,
      case let .conditions(origin, _, filters, preferences) = success.request,
      let deadline = preferences?.deadline,
      place.recommendation?.activityID != nil,
      self.recommendationPage.eligiblePlaces.contains(place)
    else {
      return nil
    }

    /// 상세 진입 후에도 최초 검색 기준점의 종류를 유지한다.
    let estimated = self.region != nil
    return RecommendationDetailViewModel.Context(
      candidates: self.recommendationPage.eligiblePlaces,
      budget: filters.maxBudgetKRWPerPerson,
      hoursVerified: place.recommendation?.hoursVerified == true,
      explanation: success.session.map { RecommendationDetailBinding(session: $0, place: place) }
    ) { candidate, departure in
      guard
        let activity = candidate.recommendation,
        let walk = activity.walkingDurationSeconds,
        walk >= 0,
        let stay = activity.estimatedDurationSeconds,
        stay > 0,
        let latest = activity.latestArrivalAt
      else {
        return nil
      }

      /// 상세를 보는 동안에도 입장 가능 시간과 최초 마감 시각을 함께 확인한다.
      let timing = ActivityTiming(
        departureAt: departure,
        walkingSeconds: walk,
        activitySeconds: stay,
        earliestArrivalAt: activity.earliestArrivalAt,
        latestArrivalAt: latest,
        deadline: deadline
      )

      guard
        timing.isFeasible
      else {
        return nil
      }

      return ActivityExecution.Schedule(
        origin: origin,
        isEstimated: estimated,
        departureAt: departure,
        walkingSeconds: walk,
        activitySeconds: stay,
        earliestArrivalAt: timing.earliestArrivalAt,
        latestArrivalAt: latest,
        endAt: timing.endAt,
        deadline: deadline
      )
    }
  }

  /// 조건 검색 결과를 추천 묶음 단위로 표시하는지 나타낸다.
  var showsRecommendationPages: Bool {
    self.resultMode == .conditions && !self.isShowingRecommendationFallback
  }

  /// 같은 추천 결과에 다음 묶음이 있는지 나타낸다.
  var canShowMoreRecommendations: Bool {
    self.showsRecommendationPages && self.recommendationPage.canExpand
  }

  /// 현재 검색 응답에서 받은 전체 후보이며 길찾기 중에도 유지한다.
  private var allPlaces: [Place] {
    switch self.searchState {
    case let .results(_, response):
      return response.places
    case let .failed(_, previousResults, _):
      return previousResults ?? []
    case .idle, .loading, .empty, .walkingEvaluationIncomplete:
      return []
    }
  }

  /// 현재 목록에 보이는 장소를 조회한 검색 모드다.
  var resultMode: PlaceSearchMode? {
    switch self.searchState {
    case let .results(mode, _):
      return mode
    case .failed(_, .some(_), _):
      return self.lastSuccess?.request.mode
    default:
      return nil
    }
  }

  /// 지도 마커로 표시할 장소. 길찾기 중에는 일반 결과 마커를 숨긴다.
  var visiblePlaces: [Place] {
    guard
      !self.isRouteActive,
      !self.isResolvingKeyword,
      self.waitStage == nil
    else {
      return []
    }

    return self.places
  }

  /// 실패 후 이전 검색 결과를 보여주는 중인지 나타낸다.
  var isShowingPreviousResults: Bool {
    if case let .failed(_, previous, _) = self.searchState {
      return previous != nil
    }
    return false
  }

  /// 선택 지역 또는 확인한 현재 위치를 검색 기준으로 사용한다.
  var searchCenter: Coordinate? {
    return self.region?.center ?? self.userCoordinate
  }

  /// 결과 시트에 표시할 제목이다.
  var resultsTitle: String {
    if self.isShowingPreviousResults {
      return "이전 검색 결과"
    }
    switch self.lastRequest {
    case .nearby:
      return "가까운 곳"
    case let .keyword(_, keyword, _):
      return keyword
    case .conditions:
      if self.hasRankedFallback {
        return "조건 기준 추천"
      }
      return self.isShowingRecommendationFallback ? "조건에 맞는 장소" : "AI 추천 결과"
    case nil:
      return "검색 결과"
    }
  }

  /// 지도 위에 표시할 검색 상태 안내. 없으면 nil이다.
  var statusBanner: StatusBanner? {
    guard
      !self.isRouteActive
    else {
      return nil
    }

    if self.hasExpiredRecommendation {
      return .expiredRecommendation
    }
    if let stage = self.waitStage {
      return .recommendationWait(stage)
    }
    if self.isResolvingKeyword {
      return .loading
    }
    switch self.searchState {
    case .idle, .results:
      return nil
    case .loading:
      return .loading
    case let .empty(mode):
      return .empty(mode: mode)
    case .walkingEvaluationIncomplete:
      return .walkingEvaluationIncomplete
    case let .failed(_, previous, walkingRouteUnavailable):
      if walkingRouteUnavailable {
        return .walkingRouteUnavailable(hasPreviousResults: previous != nil)
      }
      return .failed(
        message: self.lastErrorMessage ?? "검색 결과를 불러오지 못했어요",
        hasPreviousResults: previous != nil
      )
    }
  }

  /// 결과 시트를 보여줄지 나타낸다.
  var isResultsSheetVisible: Bool {
    return self.isSheetOpen && self.hasResultsSheetContent
  }

  /// 결과 시트에 보여줄 장소나 안내가 있는지 나타낸다.
  ///
  /// 추천 후보를 모두 숨기거나 만료했어도 마감이 남아 있으면 새 추천 요청을 안내해야 한다.
  var hasResultsSheetContent: Bool {
    guard
      self.waitStage == nil,
      !self.isRouteActive,
      !self.isResolvingKeyword
    else {
      return false
    }

    if self.currentActivitySearch != nil, !self.hasExpiredRecommendation {
      switch self.searchState {
      case .empty(.conditions), .walkingEvaluationIncomplete, .failed(_, nil, _):
        return true
      default:
        break
      }
    }
    return !self.places.isEmpty || self.isRecommendationExhausted
  }

  /// 추천 후보를 모두 숨기거나 만료했지만 마감이 남아 있어 다음 행동을 안내해야 하는지 나타낸다.
  private var isRecommendationExhausted: Bool {
    self.showsRecommendationPages && !self.hasExpiredRecommendation
      && self.recommendationPage.eligiblePlaces.isEmpty
      && !(self.recommendationPage.hiddenPlaceIDs.isEmpty
        && self.recommendationPage.expiredPlaceIDs.isEmpty)
  }

  /// 검색창과 탐색 버튼을 보여줄지 나타낸다.
  var isChromeVisible: Bool {
    return !self.isRouteActive && !self.isChromeHidden
  }

  /// 마지막 검색 실패의 사용자용 메시지다.
  private var lastErrorMessage: String?

  // MARK: Input - 위치와 지도

  /// 사용자의 현재 위치를 갱신한다.
  ///
  /// - Parameter coordinate: 확인한 현재 위치.
  func updateUserCoordinate(_ coordinate: Coordinate) {
    #if DEBUG && (targetEnvironment(simulator) || os(macOS))
    guard self.simulation == nil else { return }
    #endif
    self.userCoordinate = coordinate
    self.notify()
  }

  /// 위치 확인에 성공하면 검색 기준을 내 위치로 전환하고 지도를 옮긴다.
  ///
  /// - Parameter coordinate: 위치 서비스가 확인한 기기 좌표다. 확인에 실패하면 nil이다.
  func returnToUserLocation(at coordinate: Coordinate?) {
    guard !self.isRouteActive, let coordinate else { return }

    /// 명시적으로 선택한 지역에서 내 위치로 돌아올 때만 추천을 다시 조회한다.
    let input = self.region == nil ? nil : self.currentActivitySearch
    self.userCoordinate = coordinate
    if self.region != nil {
      self.region = nil
      self.resetPlaceSearch()
    }
    self.camera.center = coordinate
    self.pendingCameraTarget = self.camera
    self.notify()
    if let input {
      self.submitActivitySearch(input, center: coordinate)
    }
  }

  /// 안내 중에는 탐색 화면으로 돌아갈 때 쓸 카메라를 따로 유지한다.
  ///
  /// - Parameter camera: 지도 이동이 끝난 시점의 카메라다.
  func updateCamera(_ camera: MapCamera) {
    if self.isRouteActive {
      self.routeCamera = camera
    } else {
      self.camera = camera
    }
  }

  /// 현재 지도 모드에 맞춰 중심과 방향을 유지하며 확대 단계를 조절한다.
  ///
  /// - Parameters:
  ///   - delta: 변경할 확대 단계 수다. 음수이면 축소한다.
  ///   - range: 지도에서 허용하는 확대 단계 범위다.
  func zoomMap(by delta: Int, within range: ClosedRange<Int>) {
    guard range.lowerBound < range.upperBound else { return }

    if self.isRouteActive {
      self.zoomRoute(by: delta, within: range)
      return
    }

    /// 검색 결과와 별도로 이동할 지도 카메라다.
    var target = self.camera
    target.zoomLevel = min(range.upperBound, max(range.lowerBound, target.zoomLevel + delta))
    guard target.zoomLevel != self.camera.zoomLevel else { return }

    self.camera = target
    self.pendingCameraTarget = target
    self.notify()
  }

  /// 안내 중 중심과 방향을 유지한 채 확대 단계를 바꾼다.
  ///
  /// - Parameters:
  ///   - delta: 올리거나 내릴 확대 단계 수다.
  ///   - range: 지도에서 허용하는 확대 단계 범위다.
  func zoomRoute(by delta: Int, within range: ClosedRange<Int>) {
    guard self.progress != nil, var target = self.routeCamera else { return }

    /// 지도에서 지원하는 범위 안으로 제한한 확대 단계다.
    let level = min(range.upperBound, max(range.lowerBound, target.zoomLevel + delta))
    guard level != target.zoomLevel else { return }

    target.zoomLevel = level
    self.routeCamera = target
    self.pendingCameraTarget = target
    self.notify()
  }

  /// 대기 중인 지도 이동 요청을 꺼내고 비운다.
  ///
  /// - Returns: 예약된 카메라 위치이며 대기 중인 이동이 없으면 nil이다.
  func consumePendingCameraTarget() -> MapCamera? {
    defer { self.pendingCameraTarget = nil }
    return self.pendingCameraTarget
  }

  /// 지도를 지정한 위치로 옮기도록 요청한다.
  ///
  /// - Parameters:
  ///   - center: 이동할 중심 좌표.
  ///   - zoomLevel: 지도 확대 수준. nil이면 현재 수준을 유지한다.
  func moveCamera(to center: Coordinate, zoomLevel: Int? = nil) {
    /// 이동할 카메라 위치다.
    let target = MapCamera(center: center, zoomLevel: zoomLevel ?? self.camera.zoomLevel)
    self.camera = target
    self.pendingCameraTarget = target
    self.notify()
  }

  // MARK: Input - 검색

  /// 세 검색 모드에 같은 기준 좌표를 전달하고, 좌표가 없으면 요청을 보류한다.
  ///
  /// - Parameter makeRequest: 확인한 기준 좌표로 검색 요청을 만드는 함수다.
  func submitSearchAtCenter(_ makeRequest: (Coordinate) -> PlaceSearchRequest) {
    guard let center = self.searchCenter else { return }

    /// 기준 좌표를 적용한 검색 요청이다.
    let request = makeRequest(center)
    self.submitSearch(request)
    if request.mode == .nearby {
      self.focusNearby(on: center, minimumZoom: 18)
    }
  }

  /// 가까운 곳을 볼 때 사용자가 맞춘 방향과 더 높은 확대 단계를 유지한다.
  ///
  /// - Parameters:
  ///   - center: 검색 기준점 또는 선택한 장소의 좌표다.
  ///   - minimumZoom: 해당 위치를 보여 줄 최소 확대 단계다.
  private func focusNearby(on center: Coordinate, minimumZoom: Int) {
    self.camera.center = center
    self.camera.zoomLevel = max(self.camera.zoomLevel, minimumZoom)
    self.pendingCameraTarget = self.camera
    self.notify()
  }

  /// 검색어 확인이나 추천 요청 준비 중에 기존 시트와 지도 마커를 숨긴다.
  func beginKeywordLookup() {
    self.cancelPlaceSearch()
    self.isResolvingKeyword = true

    self.restoreAfterCancelledSearch()
    self.notify()
  }

  /// 지역 선택으로 이어지거나 검색을 취소하면 이전 지도 결과를 복원한다.
  func endKeywordLookup() {
    guard self.isResolvingKeyword else { return }

    self.isResolvingKeyword = false
    self.notify()
  }

  /// 같은 마감으로 다시 요청한 대기 화면인지 나타낸다.
  var isRepeatRecommendationWait: Bool {
    guard
      let deadline = self.recommendationDeadline
    else {
      return false
    }

    return self.searchReturn?.map.recommendationDeadline == deadline
  }

  /// 현재 추천의 절대 마감이 지났는지 확인한다.
  private var hasExpiredRecommendation: Bool {
    self.recommendationDeadline.map { $0 <= Date() } ?? false
  }

  /// 지도에 적용할 마감을 저장하고 만료 시점의 화면 갱신을 예약한다.
  ///
  /// - Parameter deadline: 제출 시각 기준 마감이며 상한 없는 기존 요청은 nil이다.
  private func setRecommendationDeadline(_ deadline: Date?) {
    self.deadlineTask?.cancel()
    self.deadlineTask = nil
    self.recommendationDeadline = deadline
    guard let deadline else { return }

    self.deadlineTask = Task { [weak self] in
      do {
        try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
      } catch {
        return
      }

      guard let self, self.recommendationDeadline == deadline else { return }

      self.cancelPlaceSearch()
      self.searchReturn = nil
      self.detailEntrySnapshot = nil
      self.searchState = .empty(mode: .conditions)
      self.recommendationPage = RecommendationResultsPage()
      self.lastSuccess = nil
      self.selectedPlaceID = nil
      self.isSheetOpen = false
      self.notify()
    }
  }

  /// 제출 시점의 지도를 보관하고 확정된 입력의 마감으로 대기 안내를 예약한다.
  ///
  /// - Parameter input: 사용자가 제출한 활동 검색 조건이다.
  func beginRecommendationWait(for input: ActivitySearchInput) {
    self.cancelPlaceSearch()
    self.restoreAfterCancelledSearch()
    self.saveSearchReturn()
    self.setRecommendationDeadline(input.deadline)
    self.recommendationCriteria = input.criteria
    self.waitStage = .submitted
    self.isChromeHidden = false
    /// 이전 단계가 늦어져도 제출 이후의 절대 경과 시간을 사용한다.
    let submitted = ContinuousClock.now
    self.waitTask = Task { [weak self] in
      /// 제출 후 경과할 초와 표시할 안내 단계다.
      let stages: [(Int, RecommendationWaitStage)] = [
        (1, .searching), (3, .conversion), (10, .delayed)
      ]

      for (seconds, stage) in stages {
        do {
          try await Task.sleep(
            until: submitted.advanced(by: .seconds(seconds)),
            clock: .continuous
          )
        } catch {
          return
        }

        self?.waitStage = stage
        self?.notify()
      }
    }
    self.notify()
  }

  /// 사용자 취소 시 요청과 예약한 안내를 무효화하고 직전 화면을 복원한다.
  func cancelRecommendationWait() {
    guard self.waitStage != nil else { return }

    self.cancelPlaceSearch()
    self.restoreAfterCancelledSearch()
    self.notify()
  }

  /// 다음 검색을 취소했을 때 복원할 현재 화면과 입력을 보관한다.
  private func saveSearchReturn() {
    self.searchReturn = (self.makeSnapshot(), self.recommendationCriteria, self.lastErrorMessage)
  }

  /// 예약된 안내를 해제하고 대기 화면을 닫는다.
  private func stopWaitDisplay() {
    self.waitTask?.cancel()
    self.waitTask = nil
    self.waitStage = nil
  }

  /// 검색을 시작한다. 이전 검색이 진행 중이면 취소하고 최신 요청만 반영한다.
  ///
  /// - Parameter request: 검색 요청.
  func submitSearch(_ request: PlaceSearchRequest) {
    if request.mode != .conditions {
      self.cancelPlaceSearch()
      self.restoreAfterCancelledSearch()
      self.saveSearchReturn()
      self.setRecommendationDeadline(nil)
    }
    if request.mode == .conditions {
      self.searchGeneration += 1
      self.searchTask?.cancel()
    }
    /// 이번 검색 요청의 번호다.
    let generation = self.searchGeneration

    self.detailEntrySnapshot = nil
    self.showDetailExplanation(nil)
    self.isResolvingKeyword = false
    self.lastRequest = request
    self.recommendationPage = RecommendationResultsPage()
    self.lastErrorMessage = nil
    self.selectedPlaceID = nil
    self.searchState = .loading(request: request)
    self.isSheetOpen = false
    self.isChromeHidden = false
    self.notify()

    /// MainActor에서 실행 결과를 반영하기 전에 사용할 검색 서비스다.
    let service = self.placeSearchService
    self.searchTask = Task { [weak self] in
      do {
        /// 서버에서 받은 검색 결과다.
        let response = try await service.search(request)

        try Task.checkCancellation()

        self?.finishSearch(generation: generation, request: request, response: response)
      } catch is CancellationError {
        guard let self, generation == self.searchGeneration else { return }

        self.searchTask = nil
        self.restoreAfterCancelledSearch()
        self.notify()
      } catch {
        self?.failSearch(generation: generation, request: request, error: error)
      }
    }
  }

  /// 취소된 요청의 로딩을 종료하고 직전 결과나 지도 기본 상태를 복원한다.
  private func restoreAfterCancelledSearch() {
    if let saved = self.searchReturn {
      self.stopWaitDisplay()
      self.searchReturn = nil
      self.restore(saved.map)
      self.recommendationCriteria = saved.criteria
      self.lastErrorMessage = saved.error
      return
    }
    guard case .loading = self.searchState else { return }

    if let lastSuccess = self.lastSuccess {
      self.lastRequest = lastSuccess.request
      self.recommendationCriteria = lastSuccess.criteria
      self.searchState = .results(mode: lastSuccess.request.mode, response: lastSuccess.response)
      self.recommendationPage = self.makeRecommendationPage(
        request: lastSuccess.request,
        places: lastSuccess.response.places
      )
      self.isSheetOpen = true
    } else {
      self.lastRequest = nil
      self.searchState = .idle
      self.isSheetOpen = false
    }
  }

  /// 재시도와 지역 이동은 최초 요청의 시간과 저장 범위를 보존한다.
  var currentActivitySearch: ActivitySearchInput? {
    guard
      case let .conditions(_, _, _, preferences?) = self.lastRequest,
      let deadline = preferences.deadline
    else {
      return nil
    }

    return ActivitySearchInput(
      criteria: self.recommendationCriteria,
      deadline: deadline,
      includedIDs: preferences.includedPlaceIDs
    )
  }

  /// 기준 위치가 확정된 뒤에만 제출한 조건으로 추천을 요청한다.
  ///
  /// - Parameters:
  ///   - input: 위치를 확인하기 전에 확정한 조건이다.
  ///   - center: 이번 검색의 출발점이다.
  ///   - excludedIDs: 같은 지역에서 이미 제외한 장소다.
  ///   - date: 위치 확인을 마친 시각이다.
  func submitActivitySearch(
    _ input: ActivitySearchInput,
    center: Coordinate,
    excludedIDs: [String] = [],
    at date: Date = Date()
  ) {
    guard
      let request = input.criteria.activityRequest(
        center: center,
        deadline: input.deadline,
        includedIDs: input.includedIDs,
        excludedIDs: excludedIDs,
        at: date,
        preferredTypes: { self.preferredTypes(date) }
      )
    else {
      self.cancelRecommendationWait()
      self.endKeywordLookup()
      self.onActivitySearchExpired?(input.includedIDs)
      return
    }

    if self.waitStage == nil || self.searchTask != nil {
      self.beginRecommendationWait(for: input)
    }
    self.recommendationSubmittedAt = date
    self.submitSearch(request)
  }

  /// 실패한 검색을 같은 입력으로 다시 보낸다.
  ///
  /// - Parameter date: 재시도 시 마감과 취향 동의를 확인할 시각이다.
  func retrySearch(at date: Date = Date()) {
    /// 실패하거나 도보 평가가 끝나지 않은 검색의 원래 요청이다.
    let request: PlaceSearchRequest
    switch self.searchState {
    case let .failed(failedRequest, _, _):
      request = failedRequest
    case .walkingEvaluationIncomplete:
      guard let previousRequest = self.lastRequest else { return }

      request = previousRequest
    default:
      return
    }
    if let input = self.currentActivitySearch,
      case let .conditions(center, _, _, preferences) = request {
      self.submitActivitySearch(
        input,
        center: center,
        excludedIDs: preferences?.excludedPlaceIDs ?? [],
        at: date
      )
    } else {
      self.submitSearch(request)
    }
  }

  /// 지역 선택을 확정하면 이전 장소 검색과 상세 복귀 상태를 초기화한다.
  func resetPlaceSearch() {
    self.clearSearchResults()
    self.recommendationCriteria = RecommendationCriteria()
    self.detailEntrySnapshot = nil
    self.pendingCameraTarget = nil
    self.notify()
  }

  /// 이전 장소 검색을 취소하고 뒤늦게 도착하는 응답을 무효화한다.
  private func cancelPlaceSearch() {
    self.stopWaitDisplay()
    self.searchGeneration += 1
    self.searchTask?.cancel()
    self.searchTask = nil
  }

  /// 시트가 닫힌 뒤 선택한 지역을 검색 기준점으로 적용하고 지도를 이동한다.
  ///
  /// - Parameters:
  ///   - region: 사용자가 고른 검색 기준 지역이다.
  ///   - input: 이전 지역 초기화 전에 보관한 추천 조건이다.
  func selectRegion(_ region: SearchRegion, resuming input: ActivitySearchInput? = nil) {
    self.region = region
    self.moveCamera(to: region.center, zoomLevel: MapCamera.defaultZoomLevel)
    if let input {
      self.submitActivitySearch(input, center: region.center)
    }
  }

  // MARK: Input - 결과 시트와 마커

  /// 네트워크 재요청 없이 현재 검색의 다음 추천 묶음을 표시한다.
  func showMoreRecommendations() {
    guard self.canShowMoreRecommendations else { return }

    self.recommendationPage.expand()
    self.selectedPlaceID = nil
    self.resultsScrollOffset = 0
    self.notify()
  }

  /// 결과 시트를 접는다. 결과와 마커는 유지한다.
  func closeSheet() {
    self.isSheetOpen = false
    self.notify()
  }

  /// 장소를 선택하고 결과 시트를 연다.
  ///
  /// - Parameter id: 선택할 장소 ID.
  func selectPlace(id: String) {
    guard
      self.places.contains(where: { $0.id == id })
    else {
      return
    }

    self.selectedPlaceID = id
    self.isSheetOpen = true
    self.isChromeHidden = false
    self.notify()
  }

  /// 시트 상태를 유지하고 가까운 곳에서 선택한 장소는 상세 복귀 시에도 확대해서 보여 준다.
  ///
  /// - Parameter place: 마커 또는 결과 목록에서 연 장소다.
  func highlightForDetail(_ place: Place) {
    self.selectedPlaceID = place.id
    if self.resultMode == .nearby {
      self.focusNearby(on: place.coordinate, minimumZoom: 19)
    }
  }

  /// 선택된 장소를 해제한다.
  func deselectPlace() {
    guard
      self.selectedPlaceID != nil
    else {
      return
    }

    self.selectedPlaceID = nil
    self.notify()
  }

  /// 지도 빈 곳을 탭하면 결과 시트를 접거나 복원한다. 결과가 없으면 지도만 보기를 전환한다.
  func handleBlankMapTap() {
    guard !self.isRouteActive, self.waitStage == nil else { return }

    guard
      self.hasResultsSheetContent
    else {
      self.isChromeHidden.toggle()
      self.notify()
      return
    }

    self.isChromeHidden = false
    self.isSheetOpen.toggle()
    self.notify()
  }

  // MARK: Input - 상세 진입과 길찾기

  /// 상세로 이동하기 직전의 탐색 상태를 보관한다.
  func prepareForDetailEntry() {
    self.detailEntrySnapshot = self.makeSnapshot()
  }

  /// 도보 경로 조회를 시작한다.
  ///
  /// - Parameters:
  ///   - origin: 출발지 좌표.
  ///   - destination: 도착지 장소.
  ///   - preview: 출발 핀과 함께 유지할 미리보기 경로다.
  ///   - currentLocation: 안내 직전에 확인한 실제 기기 위치다.
  ///   - previewCamera: 미리보기에서 사용자가 마지막으로 본 지도 범위다.
  func beginWalkingRoute(
    origin: Coordinate,
    destination: Place,
    preview: WalkingRoute? = nil,
    currentLocation: Coordinate? = nil,
    previewCamera: MapCamera? = nil
  ) {
    self.resetGuidance()
    self.userCoordinate = currentLocation ?? origin
    if let previewCamera {
      self.pendingCameraTarget = nil
      self.routeCamera = previewCamera
    }
    self.routeTask?.cancel()
    self.routeTask = nil
    self.routeGeneration += 1
    /// 이번 경로 요청의 번호다.
    let generation = self.routeGeneration

    self.selectedPlaceID = nil
    self.routeFailureMessage = nil
    self.routeState = .loading(origin: origin, destination: destination)
    if let preview {
      self.finishRoute(
        generation: generation,
        origin: origin,
        destination: destination,
        route: preview
      )
      return
    }
    self.notify()

    self.routeTask = Task { [weak self] in
      guard
        let self = self
      else {
        return
      }

      do {
        /// 서버에서 받은 도보 경로다.
        let route = try await self.walkingRouteService.route(
          from: origin,
          to: destination.coordinate
        )

        self.finishRoute(
          generation: generation,
          origin: origin,
          destination: destination,
          route: route
        )
      } catch is CancellationError {
        return
      } catch {
        self.failRoute(
          generation: generation,
          origin: origin,
          destination: destination,
          error: error
        )
      }
    }
  }

  /// 실패한 경로 조회를 같은 출발지와 목적지로 다시 보낸다.
  func retryWalkingRoute() {
    guard
      case let .failed(origin, destination) = self.routeState
    else {
      return
    }

    self.beginWalkingRoute(origin: origin, destination: destination)
  }

  /// 안내를 종료하고 마지막으로 확인한 위치를 중심으로 초기 탐색 화면을 표시한다.
  func endWalkingRoute() {
    guard self.isRouteActive else { return }

    self.resetGuidance()
    self.routeTask?.cancel()
    self.routeTask = nil
    // 늦게 도착한 경로 응답을 무시한다.
    self.routeGeneration += 1
    self.routeFailureMessage = nil
    self.routeState = .idle

    self.detailEntrySnapshot = nil
    self.region = nil
    self.recommendationCriteria = RecommendationCriteria()
    self.clearSearchResults()
    self.moveCamera(
      to: self.userCoordinate ?? MapCamera.default.center,
      zoomLevel: MapCamera.defaultZoomLevel
    )
  }

  /// 진행 중인 검색과 이전 응답을 무효화하고 마커와 목록을 함께 비운다.
  private func clearSearchResults() {
    self.cancelPlaceSearch()
    self.searchReturn = nil
    self.setRecommendationDeadline(nil)
    self.lastRequest = nil
    self.lastErrorMessage = nil
    self.searchState = .idle
    self.selectedPlaceID = nil
    self.isSheetOpen = false
    self.isChromeHidden = false
    self.resultsScrollOffset = 0
    self.isResolvingKeyword = false
    self.lastSuccess = nil
    self.recommendationPage = RecommendationResultsPage()
  }

  /// 상세에서 뒤로 돌아왔을 때 진입 전 상태를 복원한다.
  func restoreAfterDetail() {
    guard
      !self.isRouteActive,
      let snapshot = self.detailEntrySnapshot
    else {
      return
    }

    self.restore(snapshot)
    self.detailEntrySnapshot = nil
    self.notify()
  }

  // MARK: - 실시간 도보 안내

  /// 탭 이동과 앱 비활성화 때 경로는 유지하고 위치 수신만 멈춘다.
  ///
  /// - Parameter active: 지도 탭이 전경에 표시되는지 나타낸다.
  func setMapActive(_ active: Bool) {
    #if DEBUG
    if !active && self.isMapActive && self.progress?.hasArrived == false {
      self.walkingDebug.pause()
    }
    #endif
    #if DEBUG && (targetEnvironment(simulator) || os(macOS))
    if !active {
      self.simulationTask?.cancel()
      self.simulation?.isPlaying = false
    }
    #endif
    self.isMapActive = active
    if active {
      self.resumeTrackingIfNeeded()
    } else {
      self.progress?.interruptArrivalCheck()
      self.tracker.stop()
      self.guidanceHeading = nil
    }
  }

  /// 안내 중 마지막으로 확인한 위치로 지도 중심만 한 번 옮긴다.
  func centerOnGuidanceLocation() {
    guard self.progress != nil, let coordinate = self.userCoordinate else { return }

    /// 안내 지도의 확대 단계와 회전각을 유지할 카메라다.
    var target = self.routeCamera ?? self.camera
    target.center = coordinate
    self.routeCamera = target
    self.pendingCameraTarget = target
    self.notify()
  }

  /// 전체 경로 버튼으로 대기 중인 지도 이동을 취소하고 경로 전체를 다시 맞춘다.
  func showRouteOverview() {
    self.pendingCameraTarget = nil
    self.notify()
  }

  /// 경로가 준비되고 도착하기 전인 경우에만 위치를 받는다.
  private func resumeTrackingIfNeeded() {
    guard self.isMapActive, self.progress?.hasArrived == false else { return }

    #if DEBUG && (targetEnvironment(simulator) || os(macOS))
    guard self.simulation == nil else { return }
    #endif
    /// 이전 경로에서 지연된 위치를 제외하기 위한 요청 번호다.
    let generation = self.routeGeneration
    self.tracker.observeHeading { [weak self] heading in
      guard
        let self,
        self.isMapActive,
        generation == self.routeGeneration,
        self.progress?.hasArrived == false,
        self.guidanceHeading != heading
      else {
        return
      }

      #if DEBUG && (targetEnvironment(simulator) || os(macOS))
      guard self.simulation == nil else { return }
      #endif
      self.guidanceHeading = heading
      self.notify()
    }
    self.tracker.start { [weak self] result in
      guard
        let self,
        self.isMapActive,
        generation == self.routeGeneration,
        self.progress?.hasArrived == false
      else {
        return
      }

      #if DEBUG && (targetEnvironment(simulator) || os(macOS))
      guard self.simulation == nil else { return }
      #endif
      self.applyWalkingLocation(result)
    }
  }

  /// 실제 위치와 모의 위치에 같은 안내 및 기록 기준을 적용한다.
  ///
  /// - Parameter result: 이번 위치 측정값 또는 수신 오류다.
  private func applyWalkingLocation(_ result: Result<WalkingFix, LocationError>) {
    switch result {
    case let .success(fix):
      self.trackingMessage = fix.accuracy > 30 ? "정확한 위치를 확인하고 있어요." : nil
      self.progress?.update(at: fix.coordinate, accuracy: fix.accuracy, date: fix.date)
      if fix.accuracy <= 30 {
        self.userCoordinate = fix.coordinate
      }
      if self.progress?.hasArrived == true {
        self.guidanceHeading = nil
        self.tracker.stop()
      }
    case let .failure(error):
      self.progress?.interruptArrivalCheck()
      self.guidanceHeading = nil
      self.trackingMessage = error.userMessage
    }
    #if DEBUG
    if let progress = self.progress {
      self.walkingDebug.receive(result, progress: progress)
    }
    #endif
    self.notify()
  }

  /// 종료하거나 새 경로를 요청할 때 이전 추적 상태를 비운다.
  private func resetGuidance() {
    #if DEBUG
    #if targetEnvironment(simulator) || os(macOS)
    if self.simulation != nil {
      self.userCoordinate = self.originalLocation
    }
    self.originalLocation = nil
    self.simulationTask?.cancel()
    self.simulationTask = nil
    self.simulation = nil
    #endif
    self.walkingDebug.reset()
    #endif
    self.tracker.stop()
    self.routeCamera = nil
    self.trackingMessage = nil
    self.progress = nil
    self.guidanceHeading = nil
    self.pendingCameraTarget = nil
  }

  // MARK: Private - 검색 결과 반영

  /// 최신 요청의 검색 결과만 상태에 반영한다.
  ///
  /// - Parameters:
  ///   - generation: 요청을 구분하는 번호. 최신 번호와 다르면 무시한다.
  ///   - request: 응답을 받은 검색 요청.
  ///   - response: 서버에서 받은 응답.
  private func finishSearch(
    generation: Int,
    request: PlaceSearchRequest,
    response: PlaceSearchResponse
  ) {
    guard
      generation == self.searchGeneration
    else {
      return
    }

    self.searchTask = nil
    self.stopWaitDisplay()
    self.searchReturn = nil
    self.resultsScrollOffset = 0
    if response.places.isEmpty {
      self.searchState = request.mode == .conditions && response.walkingEvaluationIncomplete
        ? .walkingEvaluationIncomplete
        : .empty(mode: request.mode)
      self.lastSuccess = nil
      self.recommendationPage = RecommendationResultsPage()
      self.isSheetOpen = self.hasResultsSheetContent
    } else {
      self.searchState = .results(mode: request.mode, response: response)
      self.recommendationPage = self.makeRecommendationPage(
        request: request,
        places: response.places
      )
      self.lastSuccess = (
        request, response, self.recommendationCriteria,
        self.makeDetailSession(request: request, response: response)
      )
      self.isSheetOpen = true
    }
    self.notify()
  }

  /// 서버 순서의 후보에서 지금 출발해도 가능한 장소만 골라 추천 묶음을 만든다.
  ///
  /// - Parameters:
  ///   - request: 결과를 생성한 검색 조건이다.
  ///   - places: 아직 펼치지 않은 후보를 포함한 서버 순서의 장소다.
  /// - Returns: 마지막 제출 시각을 출발 시각으로 판정한 묶음이다. 마감을 알 수 없는 이전 형식의
  ///   요청은 시간 제한 없이 판정한다.
  private func makeRecommendationPage(
    request: PlaceSearchRequest,
    places: [Place]
  ) -> RecommendationResultsPage {
    /// 제출 시점에 고정한 마감이며 이전 형식의 요청에는 없다.
    let deadline: Date
    if case let .conditions(_, _, _, preferences) = request, let limit = preferences?.deadline {
      deadline = limit
    } else {
      deadline = self.recommendationDeadline ?? .distantFuture
    }
    return RecommendationResultsPage(
      places: places,
      deadline: deadline,
      departureAt: self.recommendationSubmittedAt ?? Date()
    )
  }

  /// 결과 시트가 숨김, 만료, 펼침을 반영한 묶음을 받아 지도와 상세 세션에 적용한다.
  ///
  /// 보이는 장소가 바뀌었을 때만 지도와 목록을 다시 그린다.
  ///
  /// - Parameter page: 결과 시트가 마지막으로 표시한 추천 묶음이다.
  func updateRecommendationPage(_ page: RecommendationResultsPage) {
    guard page != self.recommendationPage else { return }

    /// 마커와 목록에 표시할 장소가 달라졌는지 나타낸다.
    let changed = page.visiblePlaces != self.recommendationPage.visiblePlaces
    self.recommendationPage = page
    if let id = self.selectedPlaceID, !page.visiblePlaceIDs.contains(id) {
      self.selectedPlaceID = nil
    }
    self.updateDetailPreferences(hiddenPlaceIDs: page.hiddenPlaceIDs)
    if changed {
      self.notify()
    }
  }

  /// 상세 복귀나 앱 재활성화 때 현재 시각으로 만료된 추천 장소를 목록과 마커에서 뺀다.
  ///
  /// - Parameter now: 다시 확인할 출발 시각이다.
  func removeExpiredRecommendations(at now: Date = Date()) {
    if self.expireRecommendations(at: now) {
      self.notify()
    }
  }

  /// 같은 마감으로 입장과 종료 가능 여부를 다시 확인하고 알림은 호출한 쪽에 맡긴다.
  ///
  /// - Parameter now: 다시 확인할 출발 시각이다.
  /// - Returns: 목록에서 제외된 장소가 있으면 참이다.
  private func expireRecommendations(at now: Date) -> Bool {
    guard
      let deadline = self.recommendationDeadline
    else {
      return false
    }

    /// 만료 판정을 적용해 볼 추천 묶음의 사본이다.
    var page = self.recommendationPage
    page.removeExpiredPlaces(departureAt: now, deadline: deadline)
    guard
      page != self.recommendationPage
    else {
      return false
    }

    self.recommendationPage = page
    if let id = self.selectedPlaceID, !page.visiblePlaceIDs.contains(id) {
      self.selectedPlaceID = nil
    }
    return true
  }

  /// 마감이 정해진 추천 검색에만 전체 응답을 사용해 상세 세션을 만든다.
  ///
  /// - Parameters:
  ///   - request: 결과를 생성한 검색 조건이다.
  ///   - response: 아직 펼치지 않은 후보를 포함한 서버 응답이다.
  /// - Returns: 서명과 상세 서비스가 모두 있을 때만 사용할 세션이다.
  private func makeDetailSession(
    request: PlaceSearchRequest,
    response: PlaceSearchResponse
  ) -> RecommendationDetailSession? {
    guard
      case let .conditions(_, _, _, preferences) = request,
      let deadline = preferences?.deadline
    else {
      return nil
    }

    return RecommendationDetailSession(
      service: self.placeSearchService.recommendationDetailService,
      response: response,
      deadline: deadline,
      allowPersonalization: self.detailPreferences?.usesPreferences == true
    )
  }

  /// 표시가 끝난 상세의 요청을 정리하고 새 선택에만 설명을 전달한다.
  ///
  /// - Parameter explanation: 보이는 추천 상세의 연결이며 일반 상세나 지도에서는 nil이다.
  func showDetailExplanation(_ explanation: RecommendationDetailBinding?) {
    if self.activeExplanation !== explanation {
      self.activeExplanation?.deactivate()
      self.activeExplanation = explanation
    }
    guard let explanation else { return }

    self.updateDetailPreferences()
    explanation.activate()
  }

  /// 다른 탭에서 동의를 철회하거나 기록을 삭제하면 현재 설명도 즉시 갱신한다.
  ///
  /// - Parameter store: 마이페이지와 공유하는 활동 저장소다.
  func observeDetailPreferences(in store: FileActivityStore) {
    if let preferenceObserver {
      NotificationCenter.default.removeObserver(preferenceObserver)
    }
    self.detailPreferences = store
    self.preferenceObserver = NotificationCenter.default.addObserver(
      forName: FileActivityStore.preferencesDidChange,
      object: nil,
      queue: nil
    ) { [weak self, weak store] notification in
      guard let store, notification.object as? FileActivityStore === store else { return }

      // 저장소가 메인 액터에서 동기적으로 발행하므로 철회 직후 캐시 사용을 차단한다.
      MainActor.assumeIsolated { self?.updateDetailPreferences() }
    }
    self.updateDetailPreferences()
  }

  /// 결과 목록의 숨김 변경과 기기 동의 변경을 같은 검색에 반영한다.
  ///
  /// - Parameter hiddenPlaceIDs: 현재 검색에서 숨긴 전체 ID다. 생략하면 이전 값을 유지한다.
  func updateDetailPreferences(hiddenPlaceIDs: Set<String>? = nil) {
    guard let session = self.detailSession else { return }

    if let hiddenPlaceIDs {
      self.hiddenDetailPlaceIDs = hiddenPlaceIDs
    }
    session.update(
      hiddenPlaceIDs: self.hiddenDetailPlaceIDs,
      allowPersonalization: self.detailPreferences?.usesPreferences == true
    )
  }

  /// 최신 요청의 검색 실패를 상태에 반영한다. 같은 지역의 이전 결과가 있으면 함께 보관한다.
  ///
  /// - Parameters:
  ///   - generation: 요청을 구분하는 번호. 최신 번호와 다르면 무시한다.
  ///   - request: 실패한 검색 요청.
  ///   - error: 발생한 오류.
  private func failSearch(generation: Int, request: PlaceSearchRequest, error: Error) {
    guard
      generation == self.searchGeneration
    else {
      return
    }

    self.searchTask = nil
    self.stopWaitDisplay()
    /// 재시도 직전에 공개한 같은 검색의 목록이다.
    let saved = self.searchReturn?.map
    self.searchReturn = nil
    /// 같은 지역에서 직전에 성공한 결과다.
    let previous: [Place]?
    if let success = self.lastSuccess, success.request.center == request.center {
      previous = success.response.places
      if let saved, saved.lastRequest == success.request {
        self.recommendationPage = saved.recommendationPage
        _ = self.expireRecommendations(at: Date())
      } else {
        self.recommendationPage = self.makeRecommendationPage(
          request: success.request,
          places: success.response.places
        )
      }
    } else {
      previous = nil
    }
    /// 서버 오류가 도보 시간 확인 실패를 뜻하는지 나타낸다.
    let walkingRouteUnavailable: Bool
    switch error as? PlaceSearchError {
    case .walkingRouteUnavailable:
      walkingRouteUnavailable = true
    case .endpointUnavailable:
      walkingRouteUnavailable = false
      self.lastErrorMessage = "추천 서버 주소를 확인해 주세요."
    default:
      walkingRouteUnavailable = false
      self.lastErrorMessage = (error as? ServiceError)?.userMessage
    }
    self.searchState = .failed(
      request: request,
      previousResults: previous,
      walkingRouteUnavailable: walkingRouteUnavailable
    )
    self.isSheetOpen = self.hasResultsSheetContent
    self.notify()
  }

  // MARK: Private - 경로 반영

  /// 종료되지 않은 길찾기의 경로 결과를 상태에 반영한다.
  ///
  /// - Parameters:
  ///   - generation: 요청을 구분하는 번호. 최신 번호와 다르면 무시한다.
  ///   - origin: 출발지 좌표.
  ///   - destination: 도착지 장소.
  ///   - route: 조회한 도보 경로.
  private func finishRoute(
    generation: Int,
    origin: Coordinate,
    destination: Place,
    route: WalkingRoute
  ) {
    guard
      generation == self.routeGeneration,
      self.isRouteActive
    else {
      return
    }

    self.routeState = .loaded(origin: origin, destination: destination, route: route)
    self.progress = WalkingRouteProgress(
      route: route,
      destination: destination.coordinate,
      origin: origin
    )
    self.resumeTrackingIfNeeded()
    self.notify()
  }

  /// 종료되지 않은 길찾기의 조회 실패를 상태에 반영한다.
  ///
  /// - Parameters:
  ///   - generation: 요청을 구분하는 번호. 최신 번호와 다르면 무시한다.
  ///   - origin: 출발지 좌표.
  ///   - destination: 도착지 장소.
  ///   - error: 발생한 오류.
  private func failRoute(generation: Int, origin: Coordinate, destination: Place, error: Error) {
    guard
      generation == self.routeGeneration,
      self.isRouteActive
    else {
      return
    }

    self.routeFailureMessage = (error as? ServiceError)?.userMessage
    self.routeState = .failed(origin: origin, destination: destination)
    self.notify()
  }

  // MARK: Private - 스냅샷

  /// 지금의 탐색 상태를 스냅샷으로 만든다.
  ///
  /// - Returns: 지금의 탐색 상태를 담은 스냅샷.
  private func makeSnapshot() -> MapBrowsingSnapshot {
    return MapBrowsingSnapshot(
      region: self.region,
      lastRequest: self.lastRequest,
      searchState: self.searchState,
      camera: self.camera,
      isSheetOpen: self.isSheetOpen,
      isChromeHidden: self.isChromeHidden,
      selectedPlaceID: self.selectedPlaceID,
      resultsScrollOffset: self.resultsScrollOffset,
      recommendationPage: self.recommendationPage,
      recommendationDeadline: self.recommendationDeadline
    )
  }

  /// 상세 진입 직전의 지도 범위와 탐색 상태를 되돌린다.
  ///
  /// 조회 중에 즐겨찾기에서 길찾기를 열었다면 진행 중인 검색을 이어간다.
  ///
  /// - Parameter snapshot: 되돌릴 탐색 상태.
  private func restore(_ snapshot: MapBrowsingSnapshot) {
    switch snapshot.searchState {
    case .loading:
      break
    default:
      self.region = snapshot.region
      self.lastRequest = snapshot.lastRequest
      self.searchState = snapshot.searchState
      self.isSheetOpen = snapshot.isSheetOpen
      self.isChromeHidden = snapshot.isChromeHidden
      self.selectedPlaceID = snapshot.selectedPlaceID
      self.resultsScrollOffset = snapshot.resultsScrollOffset
      self.recommendationPage = snapshot.recommendationPage
      self.setRecommendationDeadline(snapshot.recommendationDeadline)
      _ = self.expireRecommendations(at: Date())
    }

    self.camera = snapshot.camera
    self.pendingCameraTarget = snapshot.camera
  }

  /// 상태가 바뀌었음을 화면에 알린다.
  private func notify() {
    self.onChange?()
  }
}

#if DEBUG && (targetEnvironment(simulator) || os(macOS))
// MARK: - 모의 보행

/// 디버그 패널에서 선택한 경로를 재생하고 위치 입력을 전환한다.
extension MainMapViewModel {
  /// 모의 보행을 제어하는 동작이다.
  enum SimulationAction {
    /// 이동과 일시 정지를 전환한다.
    case play
    /// 경로 이탈과 복귀를 전환한다.
    case deviation
    /// 마지막 지점에서 도착 확인을 시작한다.
    case arrival
    /// 처음 상태로 돌아가 기기 위치를 다시 받는다.
    case reset
  }

  /// 기존 경로 조회 결과를 유지한 채 재생 상태만 바꾼다.
  ///
  /// - Parameter action: 패널에서 선택한 동작이다.
  func controlSimulation(_ action: SimulationAction) {
    guard self.isMapActive, let progress = self.progress else { return }
    guard case let .loaded(origin, destination, route) = self.routeState else { return }

    if action == .reset {
      self.beginWalkingRoute(origin: origin, destination: destination, preview: route)
      return
    }
    guard !progress.hasArrived else { return }

    if self.simulation == nil {
      guard let simulation = WalkingSimulation(points: progress.simulationPoints) else { return }

      self.tracker.stop()
      self.guidanceHeading = nil
      self.originalLocation = self.userCoordinate
      self.simulation = simulation
      self.progress = WalkingRouteProgress(
        route: route,
        destination: destination.coordinate,
        origin: origin
      )
    }

    self.simulationTask?.cancel()
    self.progress?.interruptArrivalCheck()
    switch action {
    case .play:
      self.simulation?.isPlaying.toggle()
    case .deviation:
      self.simulation?.toggleDeviation(using: progress)
    case .arrival:
      self.simulation?.approachDestination()
    case .reset:
      return
    }

    self.publishSimulation()
    guard self.simulation?.isPlaying == true else { return }

    self.simulationTask = Task { [weak self] in
      while !Task.isCancelled {
        do {
          try await Task.sleep(for: .seconds(1))
        } catch {
          return
        }

        guard let self, !Task.isCancelled, self.simulation?.isPlaying == true else { return }

        self.simulation?.advance(1.5)
        self.publishSimulation()
      }
    }
  }

  /// 현재 모의 위치를 전달하고 도착 또는 경로 끝에서 재생을 멈춘다.
  private func publishSimulation() {
    guard let simulation = self.simulation else { return }

    /// 이탈하거나 멈춰 있을 때는 이동 속도가 0이다.
    let moving = simulation.isPlaying && simulation.deviation == nil && !simulation.atEnd

    /// 안내 판정과 CSV에 함께 사용할 모의 측정값이다.
    let fix = WalkingFix(
      coordinate: simulation.deviation ?? simulation.position,
      accuracy: 5,
      date: Date(),
      speed: moving ? 1.5 : 0
    )

    self.applyWalkingLocation(.success(fix))

    /// 경로 끝에서도 도착 확인 중에는 다음 위치 측정을 기다린다.
    let reachedEnd = simulation.atEnd && simulation.deviation == nil
    /// 도착 조건을 충족하지 못하고 경로가 끝나면 재생만 멈춘다.
    let shouldStopAtEnd = reachedEnd && self.progress?.isConfirmingArrival == false
    if self.progress?.hasArrived == true || shouldStopAtEnd {
      self.simulation?.isPlaying = false
      self.notify()
    }
  }
}
#endif
