import Foundation

/// 메인 지도의 검색·결과 시트·길찾기 상태를 한 곳에서 관리한다.
/// UIKit과 지도 SDK 객체 없이 Swift 값 타입으로 상태를 표현한다.
final class MainMapViewModel {
  // MARK: Dependencies

  /// 장소를 검색하는 서비스.
  private let placeSearchService: PlaceSearchService
  /// 도보 경로를 조회하는 서비스.
  private let walkingRouteService: WalkingRouteService

  // MARK: Output

  /// 상태가 바뀔 때마다 호출된다.
  var onChange: (() -> Void)?

  /// 현재 검색 상태.
  private(set) var searchState: SearchState = .idle
  /// 현재 도보 길찾기 상태.
  private(set) var routeState: WalkingRouteState = .idle
  /// 경로 조회 실패 시 화면에 표시할 오류 문구다.
  private(set) var routeFailureMessage: String?
  /// 사용자가 직접 고른 검색 기준 지역. 없으면 현재 위치를 쓴다.
  private(set) var region: SearchRegion?
  /// 마지막으로 보낸 검색 요청.
  private(set) var lastRequest: PlaceSearchRequest?
  /// 마지막으로 적용한 추천 입력 화면의 선택값이다.
  var recommendationCriteria = RecommendationCriteria()
  /// 지역이 바뀌면 재실행할 마지막 키워드 또는 추천 요청이다.
  private var lastRegionalRequest: PlaceSearchRequest?
  /// 확인한 사용자의 현재 위치.
  private(set) var userCoordinate: Coordinate?
  /// 결과 시트가 열려 있는지 여부.
  private(set) var isSheetOpen = false
  /// 검색창과 탐색 버튼을 숨긴 지도만 보기 상태인지 여부.
  private(set) var isChromeHidden = false
  /// 지도에서 선택한 장소 ID.
  private(set) var selectedPlaceID: String?
  /// 결과 목록의 스크롤 위치. 시트를 접거나 상세에서 돌아와도 유지한다.
  var resultsScrollOffset: Double = 0
  /// 지도의 현재 중심과 확대 수준.
  private(set) var camera = MapCamera.default
  /// 화면이 한 번만 소비하는 지도 이동 요청.
  private(set) var pendingCameraTarget: MapCamera?
  /// 상세 화면으로 이동하기 직전에 보관한 탐색 상태.
  private(set) var detailEntrySnapshot: MapBrowsingSnapshot?

  // MARK: Private state

  /// 진행 중인 검색 작업.
  private var searchTask: Task<Void, Never>?
  /// 진행 중인 경로 조회 작업.
  private var routeTask: Task<Void, Never>?
  /// 검색 요청을 구분하는 번호. 최신 요청만 반영하는 데 쓴다.
  private var searchGeneration = 0
  /// 경로 요청을 구분하는 번호. 종료 뒤 늦은 응답을 무시하는 데 쓴다.
  private var routeGeneration = 0
  /// 직전에 성공한 결과와 그 기준점. 같은 지역에서 실패했을 때 `이전 검색 결과`로 보여준다.
  private var lastSuccess: (center: Coordinate, mode: PlaceSearchMode, places: [Place])?
  /// 현재 표시할 추천 결과 묶음이다.
  private var recommendationPage = RecommendationResultsPage()

  /// 검색과 경로 서비스를 받아 ViewModel을 만든다.
  ///
  /// - Parameters:
  ///   - placeSearchService: 장소 검색 서비스.
  ///   - walkingRouteService: 도보 경로 조회 서비스.
  init(placeSearchService: PlaceSearchService, walkingRouteService: WalkingRouteService) {
    self.placeSearchService = placeSearchService
    self.walkingRouteService = walkingRouteService
  }

  /// 진행 중인 검색과 경로 작업을 취소한다.
  deinit {
    self.searchTask?.cancel()
    self.routeTask?.cancel()
  }

  // MARK: Derived

  /// 길찾기가 진행 중인지 여부.
  var isRouteActive: Bool {
    return self.routeState != .idle
  }

  /// 목록과 마커에 표시할 결과다. 추천에서는 현재 묶음만 돌려준다.
  var places: [Place] {
    /// 조회에서 받은 전체 장소다.
    let places = self.allPlaces
    return self.resultMode == .conditions ? self.recommendationPage.places(in: places) : places
  }

  /// 현재 표시하는 결과가 어떤 검색에서 왔는지 나타낸다.
  var resultMode: PlaceSearchMode? {
    switch self.searchState {
    case let .results(mode, _):
      return mode
    case .failed(_, .some):
      return self.lastSuccess?.mode
    case .idle, .loading, .empty, .failed(_, .none):
      return nil
    }
  }

  /// 같은 추천 결과에 다음 묶음이 있는지 나타낸다.
  var canShowMoreRecommendations: Bool {
    self.resultMode == .conditions
      && self.recommendationPage.canAdvance(count: self.allPlaces.count)
  }

  /// 현재 검색 응답에서 받은 전체 후보이며 길찾기 중에도 유지한다.
  private var allPlaces: [Place] {
    switch self.searchState {
    case let .results(_, places):
      return places
    case let .failed(_, previousResults):
      return previousResults ?? []
    case .idle, .loading, .empty:
      return []
    }
  }

  /// 현재 목록에 보이는 장소를 조회한 검색 모드다.
  var resultMode: PlaceSearchMode? {
    switch self.searchState {
    case let .results(mode, _):
      return mode
    case .failed(_, .some(_)):
      return self.lastSuccess?.request.mode
    default:
      return nil
    }
  }

  /// 지도 마커로 표시할 장소. 길찾기 중에는 일반 결과 마커를 숨긴다.
  var visiblePlaces: [Place] {
    return self.isRouteActive ? [] : self.places
  }

  /// 실패 후 이전 검색 결과를 보여주는 중인지 여부.
  var isShowingPreviousResults: Bool {
    if case let .failed(_, previous) = self.searchState {
      return previous != nil
    }
    return false
  }

  /// 새 검색의 기준점. 수동 지역 > 현재 위치 > 기본 지역 순서로 사용한다.
  var searchCenter: Coordinate {
    return self.region?.center ?? self.userCoordinate ?? MapCamera.defaultCenter
  }

  /// 결과 시트에 표시할 제목.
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
      return "AI 추천 결과"
    case nil:
      return "검색 결과"
    }
  }

  /// 지도 위에 표시할 검색 상태 안내. 없으면 nil이다.
  var statusBanner: StatusBanner? {
    guard !self.isRouteActive else {
      return nil
    }
    switch self.searchState {
    case .idle, .results:
      return nil
    case .loading:
      return .loading
    case let .empty(mode):
      return .empty(mode: mode)
    case let .failed(_, previous):
      return .failed(
        message: self.lastErrorMessage ?? "검색 결과를 불러오지 못했어요",
        hasPreviousResults: previous != nil
      )
    }
  }

  /// 결과 시트를 보여줄지 여부.
  var isResultsSheetVisible: Bool {
    return !self.isRouteActive && self.isSheetOpen && !self.places.isEmpty
  }

  /// 검색창과 탐색 버튼을 보여줄지 여부.
  var isChromeVisible: Bool {
    return !self.isRouteActive && !self.isChromeHidden
  }

  /// 마지막 검색 실패의 사용자용 메시지.
  private var lastErrorMessage: String?

  // MARK: Input - 위치와 지도

  /// 사용자의 현재 위치를 갱신한다.
  ///
  /// - Parameter coordinate: 확인한 현재 위치.
  func updateUserCoordinate(_ coordinate: Coordinate) {
    self.userCoordinate = coordinate
    self.notify()
  }

  /// 사용자가 지도를 움직인 뒤의 카메라를 보관한다. 길찾기 중에는 덮어쓰지 않는다.
  func updateCamera(_ camera: MapCamera) {
    guard !self.isRouteActive else {
      return
    }
    self.camera = camera
  }

  /// 대기 중인 지도 이동 요청을 꺼내고 비운다.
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
    /// 이동할 카메라 위치.
    let target = MapCamera(center: center, zoomLevel: zoomLevel ?? self.camera.zoomLevel)
    self.camera = target
    self.pendingCameraTarget = target
    self.notify()
  }

  // MARK: Input - 검색

  /// 검색을 시작한다. 이전 검색이 진행 중이면 취소하고 최신 요청만 반영한다.
  ///
  /// - Parameter request: 검색 요청.
  func submitSearch(_ request: PlaceSearchRequest) {
    self.searchTask?.cancel()
    self.searchGeneration += 1
    /// 이번 검색 요청의 번호.
    let generation = self.searchGeneration

    self.lastRequest = request
    self.recommendationPage = RecommendationResultsPage()
    if request.mode != .nearby {
      self.lastRegionalRequest = request
    }
    self.lastErrorMessage = nil
    self.selectedPlaceID = nil
    self.searchState = .loading(request: request)
    self.isSheetOpen = false
    self.isChromeHidden = false
    self.notify()

    self.searchTask = Task { [weak self] in
      guard let self = self else {
        return
      }
      do {
        /// 서버에서 받은 검색 결과.
        let response = try await self.placeSearchService.search(request)
        self.finishSearch(generation: generation, request: request, response: response)
      } catch is CancellationError {
        return
      } catch {
        self.failSearch(generation: generation, request: request, error: error)
      }
    }
  }

  /// 실패한 검색을 같은 입력으로 다시 보낸다.
  func retrySearch() {
    guard case let .failed(request, _) = self.searchState else {
      return
    }
    self.submitSearch(request)
  }

  /// 지역을 바꾸고 키워드나 조건 검색이 있었으면 새 좌표로 다시 실행한다.
  ///
  /// - Parameters:
  ///   - region: 사용자가 고른 검색 기준 지역.
  ///   - pendingRequest: 위치 확인에 실패해 첫 제출을 기다리던 검색 요청.
  func selectRegion(_ region: SearchRegion, pendingRequest: PlaceSearchRequest? = nil) {
    guard self.region?.center != region.center || pendingRequest != nil else {
      self.region = region
      self.moveCamera(to: region.center, zoomLevel: MapCamera.defaultZoomLevel)
      return
    }
    self.region = region
    self.lastSuccess = nil

    if let request = pendingRequest ?? self.lastRegionalRequest {
      self.submitSearch(request.moving(to: region.center))
    } else {
      self.searchTask?.cancel()
      self.searchTask = nil
      self.searchGeneration += 1
      self.lastRequest = nil
      self.searchState = .idle
      self.selectedPlaceID = nil
      self.isSheetOpen = false
      self.isChromeHidden = false
      self.resultsScrollOffset = 0
    }
    self.moveCamera(to: region.center, zoomLevel: MapCamera.defaultZoomLevel)
  }

  /// 수동 검색 지역을 유지하면서 현재 위치를 기준으로 가까운 곳을 검색한다.
  ///
  /// - Parameter coordinate: 현재 위치의 위도와 경도.
  func searchNearby(from coordinate: Coordinate) {
    self.userCoordinate = coordinate
    self.submitSearch(.nearby(center: coordinate))
    self.moveCamera(to: coordinate, zoomLevel: MapCamera.defaultZoomLevel)
  }

  // MARK: Input - 결과 시트와 마커

  /// 네트워크 재요청 없이 현재 검색의 다음 추천 묶음을 표시한다.
  func showMoreRecommendations() {
    guard self.canShowMoreRecommendations else { return }
    self.recommendationPage.advance(count: self.allPlaces.count)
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
    guard self.places.contains(where: { $0.id == id }) else {
      return
    }
    self.selectedPlaceID = id
    self.isSheetOpen = true
    self.isChromeHidden = false
    self.notify()
  }

  /// 선택된 장소를 해제한다.
  func deselectPlace() {
    guard self.selectedPlaceID != nil else {
      return
    }
    self.selectedPlaceID = nil
    self.notify()
  }

  /// 지도 빈 곳을 탭하면 결과 시트를 접거나 복원한다. 결과가 없으면 지도만 보기를 전환한다.
  func handleBlankMapTap() {
    guard !self.isRouteActive else {
      return
    }

    guard !self.places.isEmpty else {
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
  ///   - route: 편집 화면에서 조회한 경로. 없으면 서비스에서 조회한다.
  func beginWalkingRoute(origin: Coordinate, destination: Place, route: WalkingRoute? = nil) {
    self.routeTask?.cancel()
    self.routeGeneration += 1
    /// 이번 경로 요청의 번호.
    let generation = self.routeGeneration

    self.selectedPlaceID = nil
    self.routeFailureMessage = nil
    if let route {
      self.routeState = .loaded(origin: origin, destination: destination, route: route)
      self.notify()
      return
    }
    self.routeState = .loading(origin: origin, destination: destination)
    self.notify()

    self.routeTask = Task { [weak self] in
      guard let self = self else {
        return
      }
      do {
        /// 서버에서 받은 도보 경로.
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
    guard case let .failed(origin, destination) = self.routeState else {
      return
    }
    self.beginWalkingRoute(origin: origin, destination: destination)
  }

  /// 안내를 종료하고 상세 진입 전의 탐색 상태로 돌아간다. 검색은 다시 실행하지 않는다.
  func endWalkingRoute() {
    self.routeTask?.cancel()
    self.routeTask = nil
    // 늦게 도착한 경로 응답을 무시한다.
    self.routeGeneration += 1
    self.routeFailureMessage = nil
    self.routeState = .idle

    if let snapshot = self.detailEntrySnapshot {
      self.restore(snapshot)
      self.detailEntrySnapshot = nil
    }
    self.notify()
  }

  /// 상세에서 뒤로 돌아왔을 때 진입 전 상태를 복원한다.
  func restoreAfterDetail() {
    guard !self.isRouteActive, let snapshot = self.detailEntrySnapshot else {
      return
    }
    self.restore(snapshot)
    self.detailEntrySnapshot = nil
    self.notify()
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
    guard generation == self.searchGeneration else {
      return
    }
    // 최신 요청만 반영한다.
    self.resultsScrollOffset = 0
    if response.places.isEmpty {
      self.searchState = .empty(mode: request.mode)
      self.lastSuccess = nil
      self.isSheetOpen = false
    } else {
      self.searchState = .results(mode: request.mode, places: response.places)
      self.lastSuccess = (request.center, request.mode, response.places)
      self.isSheetOpen = true
    }
    self.notify()
  }

  /// 최신 요청의 검색 실패를 상태에 반영한다. 같은 지역의 이전 결과가 있으면 함께 보관한다.
  ///
  /// - Parameters:
  ///   - generation: 요청을 구분하는 번호. 최신 번호와 다르면 무시한다.
  ///   - request: 실패한 검색 요청.
  ///   - error: 발생한 오류.
  private func failSearch(generation: Int, request: PlaceSearchRequest, error: Error) {
    guard generation == self.searchGeneration else {
      return
    }
    /// 같은 지역에서 직전에 성공한 결과.
    let previous: [Place]?
    if let success = self.lastSuccess, success.request.center == request.center {
      previous = success.places
    } else {
      previous = nil
    }
    if let searchError = error as? PlaceSearchError, case .endpointUnavailable = searchError {
      self.lastErrorMessage = "추천 서버 주소를 확인해 주세요."
    } else {
      self.lastErrorMessage = (error as? ServiceError)?.userMessage
    }
    self.searchState = .failed(request: request, previousResults: previous)
    self.isSheetOpen = previous != nil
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
    guard generation == self.routeGeneration, self.isRouteActive else {
      return
    }
    self.routeState = .loaded(origin: origin, destination: destination, route: route)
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
    guard generation == self.routeGeneration, self.isRouteActive else {
      return
    }
    self.routeFailureMessage = (error as? ServiceError)?.userMessage
    self.routeState = .failed(origin: origin, destination: destination)
    self.notify()
  }

  // MARK: Private - 스냅샷

  /// 지금의 탐색 상태를 스냅샷으로 만든다.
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
      recommendationPage: self.recommendationPage
    )
  }

  /// 상세 진입 직전의 지도 범위와 탐색 상태를 되돌린다.
  ///
  /// 조회 중에 즐겨찾기에서 길찾기를 열었다면 진행 중인 검색을 이어간다.
  ///
  /// - Parameter snapshot: 되돌릴 탐색 상태.
  private func restore(_ snapshot: MapBrowsingSnapshot) {
    // 진행 중이던 검색은 상태를 덮어쓰지 않도록 취소한다.
    self.searchTask?.cancel()
    self.searchGeneration += 1
    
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
    }
    
    self.camera = snapshot.camera
    self.pendingCameraTarget = snapshot.camera
  }

  /// 상태가 바뀌었음을 화면에 알린다.
  private func notify() {
    self.onChange?()
  }
}
