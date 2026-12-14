import Foundation

/// 메인 지도의 검색·결과 시트·길찾기 상태를 한 곳에서 관리한다.
/// UIKit과 지도 SDK 객체 없이 Swift 값 타입으로 상태를 표현한다.
final class MainMapViewModel {
  // MARK: Dependencies

  private let placeSearchService: PlaceSearchService
  private let walkingRouteService: WalkingRouteService

  // MARK: Output

  /// 상태가 바뀔 때마다 호출된다.
  var onChange: (() -> Void)?

  private(set) var searchState: SearchState = .idle
  private(set) var routeState: WalkingRouteState = .idle
  private(set) var region: SearchRegion?
  private(set) var lastRequest: PlaceSearchRequest?
  private(set) var userCoordinate: Coordinate?
  private(set) var isSheetOpen = false
  private(set) var isChromeHidden = false
  private(set) var selectedPlaceID: String?
  /// 결과 목록의 스크롤 위치. 시트를 접거나 상세에서 돌아와도 유지한다.
  var resultsScrollOffset: Double = 0
  private(set) var camera = MapCamera.default
  /// 화면이 한 번만 소비하는 지도 이동 요청.
  private(set) var pendingCameraTarget: MapCamera?
  private(set) var detailEntrySnapshot: MapBrowsingSnapshot?

  // MARK: Private state

  private var searchTask: Task<Void, Never>?
  private var routeTask: Task<Void, Never>?
  private var searchGeneration = 0
  private var routeGeneration = 0
  /// 직전에 성공한 결과와 그 기준점. 같은 지역에서 실패했을 때 `이전 검색 결과`로 보여준다.
  private var lastSuccess: (center: Coordinate, places: [Place])?

  init(placeSearchService: PlaceSearchService, walkingRouteService: WalkingRouteService) {
    self.placeSearchService = placeSearchService
    self.walkingRouteService = walkingRouteService
  }

  deinit {
    self.searchTask?.cancel()
    self.routeTask?.cancel()
  }

  // MARK: Derived

  var isRouteActive: Bool {
    return self.routeState != .idle
  }

  /// 보관 중인 검색 결과. 길찾기 중에도 유지한다.
  var places: [Place] {
    switch self.searchState {
    case let .results(_, places):
      return places
    case let .failed(_, previousResults):
      return previousResults ?? []
    case .idle, .loading, .empty:
      return []
    }
  }

  /// 지도 마커로 표시할 장소. 길찾기 중에는 일반 결과 마커를 숨긴다.
  var visiblePlaces: [Place] {
    return self.isRouteActive ? [] : self.places
  }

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

  var resultsTitle: String {
    if self.isShowingPreviousResults {
      return "이전 검색 결과"
    }
    switch self.lastRequest {
    case .nearby:
      return "가까운 곳"
    case let .keyword(_, keyword, _):
      return keyword
    case let .conditions(_, keyword, _):
      return keyword ?? "추천 결과"
    case nil:
      return "검색 결과"
    }
  }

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

  private var lastErrorMessage: String?

  // MARK: Input - 위치와 지도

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

  func moveCamera(to center: Coordinate, zoomLevel: Int? = nil) {
    let target = MapCamera(center: center, zoomLevel: zoomLevel ?? self.camera.zoomLevel)
    self.camera = target
    self.pendingCameraTarget = target
    self.notify()
  }

  // MARK: Input - 검색

  func submitSearch(_ request: PlaceSearchRequest) {
    self.searchTask?.cancel()
    self.searchGeneration += 1
    let generation = self.searchGeneration

    self.lastRequest = request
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
        let response = try await self.placeSearchService.search(request)
        self.finishSearch(generation: generation, request: request, response: response)
      } catch is CancellationError {
        return
      } catch {
        self.failSearch(generation: generation, request: request, error: error)
      }
    }
  }

  func retrySearch() {
    guard case let .failed(request, _) = self.searchState else {
      return
    }
    self.submitSearch(request)
  }

  /// 새 기준 지역을 적용한다. 이전 검색이 있으면 같은 검색어와 조건으로 다시 검색한다.
  func selectRegion(_ region: SearchRegion) {
    self.region = region
    self.lastSuccess = nil
    self.moveCamera(to: region.center, zoomLevel: MapCamera.defaultZoomLevel)

    if let request = self.lastRequest {
      self.submitSearch(request.moving(to: region.center))
    } else {
      self.searchState = .idle
      self.notify()
    }
  }

  /// 현재 위치를 기준으로 가까운 곳을 검색한다. 수동 지역 선택은 해제한다.
  func searchNearby(from coordinate: Coordinate) {
    self.region = nil
    self.userCoordinate = coordinate
    self.moveCamera(to: coordinate, zoomLevel: MapCamera.defaultZoomLevel)
    self.submitSearch(.nearby(center: coordinate))
  }

  // MARK: Input - 결과 시트와 마커

  func closeSheet() {
    self.isSheetOpen = false
    self.notify()
  }

  func selectPlace(id: String) {
    guard self.places.contains(where: { $0.id == id }) else {
      return
    }
    self.selectedPlaceID = id
    self.isSheetOpen = true
    self.isChromeHidden = false
    self.notify()
  }

  func deselectPlace() {
    guard self.selectedPlaceID != nil else {
      return
    }
    self.selectedPlaceID = nil
    self.notify()
  }

  /// 지도의 빈 곳을 탭했을 때의 상태 전환.
  func handleBlankMapTap() {
    guard !self.isRouteActive else {
      return
    }

    guard !self.places.isEmpty else {
      self.isChromeHidden.toggle()
      self.notify()
      return
    }

    if self.isChromeHidden {
      // 지도만 보기 → 기존 결과 시트와 탐색 요소 복원
      self.isChromeHidden = false
      self.isSheetOpen = true
    } else if self.isSheetOpen {
      // 시트가 열린 상태 → 지도만 보기
      self.isSheetOpen = false
      self.isChromeHidden = true
      self.selectedPlaceID = nil
    } else {
      // 시트만 접힌 상태 → 같은 목록 다시 열기
      self.isSheetOpen = true
    }
    self.notify()
  }

  // MARK: Input - 상세 진입과 길찾기

  /// 상세로 이동하기 직전의 탐색 상태를 보관한다.
  func prepareForDetailEntry() {
    self.detailEntrySnapshot = self.makeSnapshot()
  }

  func beginWalkingRoute(origin: Coordinate, destination: Place) {
    self.routeTask?.cancel()
    self.routeGeneration += 1
    let generation = self.routeGeneration

    self.selectedPlaceID = nil
    self.routeState = .loading(origin: origin, destination: destination)
    self.notify()

    self.routeTask = Task { [weak self] in
      guard let self = self else {
        return
      }
      do {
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

  func retryWalkingRoute() {
    guard case let .failed(origin, destination, _) = self.routeState else {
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
      self.lastSuccess = (request.center, response.places)
      self.isSheetOpen = true
    }
    self.notify()
  }

  private func failSearch(generation: Int, request: PlaceSearchRequest, error: Error) {
    guard generation == self.searchGeneration else {
      return
    }
    let previous: [Place]?
    if let success = self.lastSuccess, success.center == request.center {
      previous = success.places
    } else {
      previous = nil
    }
    self.lastErrorMessage = (error as? ServiceError)?.userMessage
    self.searchState = .failed(request: request, previousResults: previous)
    self.isSheetOpen = previous != nil
    self.notify()
  }

  // MARK: Private - 경로 반영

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

  private func failRoute(generation: Int, origin: Coordinate, destination: Place, error: Error) {
    guard generation == self.routeGeneration, self.isRouteActive else {
      return
    }
    let message = (error as? ServiceError)?.userMessage ?? "경로를 불러오지 못했어요."
    self.routeState = .failed(origin: origin, destination: destination, message: message)
    self.notify()
  }

  // MARK: Private - 스냅샷

  private func makeSnapshot() -> MapBrowsingSnapshot {
    return MapBrowsingSnapshot(
      region: self.region,
      lastRequest: self.lastRequest,
      searchState: self.searchState,
      camera: self.camera,
      isSheetOpen: self.isSheetOpen,
      isChromeHidden: self.isChromeHidden,
      selectedPlaceID: self.selectedPlaceID,
      resultsScrollOffset: self.resultsScrollOffset
    )
  }

  private func restore(_ snapshot: MapBrowsingSnapshot) {
    // 진행 중이던 검색은 상태를 덮어쓰지 않도록 취소한다.
    self.searchTask?.cancel()
    self.searchGeneration += 1

    self.region = snapshot.region
    self.lastRequest = snapshot.lastRequest
    self.searchState = snapshot.searchState
    self.isSheetOpen = snapshot.isSheetOpen
    self.isChromeHidden = snapshot.isChromeHidden
    self.selectedPlaceID = snapshot.selectedPlaceID
    self.resultsScrollOffset = snapshot.resultsScrollOffset
    self.camera = snapshot.camera
    self.pendingCameraTarget = snapshot.camera
  }

  private func notify() {
    self.onChange?()
  }
}
