import UIKit

/// 메인 지도의 검색 상태를 건드리지 않고 검색 화면과 결과 목록을 길찾기에 연결한다.
final class WalkingEndpointSearchCoordinator {
  /// 검색 대상 입력란이다.
  private let field: WalkingDirectionsViewModel.Field
  /// 길찾기에서 쓰는 검색 및 위치 서비스다.
  private let model: WalkingDirectionsViewModel
  /// 선택이 끝나면 돌아갈 화면이다.
  private weak var editor: WalkingDirectionsViewController?
  /// 검색어를 입력하는 화면이다.
  private weak var search: PlaceSearchViewController?
  /// 검색 화면을 닫을 때 중단할 위치 확인 작업이다.
  private var locationTask: Task<Void, Never>?

  /// 같은 장소 검색 화면에 길찾기 전용 입력 동작을 연결한다.
  ///
  /// - Parameters:
  ///   - editor: 선택 결과를 반영할 화면이다.
  ///   - search: 세그웨이에서 만든 검색 화면이다.
  ///   - model: 출발지와 도착지를 관리하는 상태다.
  ///   - field: 변경할 입력란이다.
  init(
    editor: WalkingDirectionsViewController,
    search: PlaceSearchViewController,
    model: WalkingDirectionsViewModel,
    field: WalkingDirectionsViewModel.Field
  ) {
    self.editor = editor
    self.search = search
    self.model = model
    self.field = field
    search.recentSearchStore = model.history
    search.endpointTitle = field.rawValue + " 검색"
    search.onClose = { [weak self] in
      self?.locationTask?.cancel()
      self?.search?.dismiss(animated: true)
    }
    search.onSubmit = { [weak self] keyword in
      guard
        let self,
        let search = self.search,
        search.presentedViewController == nil
      else {
        return
      }

      /// 공백을 제거한 최종 검색어다.
      let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !query.isEmpty else { return }

      self.locationTask?.cancel()
      self.model.history.add(query)
      search.view.endEditing(true)
      search.performSegue(withIdentifier: "ShowEndpointResults", sender: query)
    }
  }

  /// 기기 위치를 확인한 뒤에만 선택을 확정한다.
  func selectCurrentLocation() {
    self.locationTask?.cancel()
    self.locationTask = Task { [weak self] in
      guard let self, let search = self.search else { return }

      do {
        /// 현재 위치를 도착지로 고르면 선택 당시의 좌표를 유지한다.
        let point = try await self.model.locationService.currentCoordinate()

        try Task.checkCancellation()

        self.finish(.current(at: point))
      } catch {
        guard !Task.isCancelled else { return }

        MainMapCoordinator.showWalkingLocationProblem(
          error as? LocationError ?? .unavailable,
          from: search
        ) { [weak self] in self?.selectCurrentLocation() }
      }
    }
  }

  /// 검색 결과를 누르면 장소 상세를 거치지 않고 해당 지점을 적용한다.
  ///
  /// - Parameters:
  ///   - results: 기존 장소 목록과 동일한 행을 표시하는 화면이다.
  ///   - query: 사용자가 제출한 검색어다.
  func prepare(_ results: SearchResultsViewController, query: String) {
    results.closeEndpoints = { [weak self, weak results] in
      results?.dismiss(animated: true) { self?.search?.resumeEndpointSearch() }
    }
    results.endpointQuery = query
    results.loadEndpoints = { [model] in try await model.searchEndpoints(query) }
    results.onEndpoint = { [weak self] place in self?.finish(WalkingEndpoint(place: place)) }
  }

  /// 입력 화면과 목록을 함께 닫은 뒤 선택한 좌표로 경로를 갱신한다.
  ///
  /// - Parameter endpoint: 원본 좌표를 유지한 출발지 또는 도착지다.
  private func finish(_ endpoint: WalkingEndpoint) {
    guard
      let editor = self.editor,
      let search = self.search,
      !search.isBeingDismissed
    else {
      return
    }

    search.presentedViewController?.view.isUserInteractionEnabled = false
    editor.dismiss(animated: true) { [weak editor, field] in
      editor?.applyEndpoint(endpoint, to: field)
    }
  }
}
