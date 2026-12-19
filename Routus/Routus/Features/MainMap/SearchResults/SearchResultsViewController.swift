import UIKit

/// 지도에 적용된 장소 목록을 표시하고 장소 선택과 추천 조건 진입을 처리하는 하단 시트다.
@MainActor
final class SearchResultsViewController: UIViewController {
  /// 결과 시트의 제목이다.
  @IBOutlet private weak var sheetTitleLabel: UILabel!
  /// 결과 시트를 닫는 버튼이다.
  @IBOutlet private weak var sheetCloseButton: UIButton!
  /// 검색 결과 장소 목록이다.
  @IBOutlet private weak var resultsTableView: UITableView!
  /// 추천 활동을 생성하지 못했을 때 장소 목록 위에 표시할 안내다.
  @IBOutlet private weak var recommendationNoticeLabel: UILabel!
  /// 편도와 현장 시간만 합산한다는 안내다.
  @IBOutlet private weak var scopeLabel: UILabel!
  /// 아직 공개하지 않은 추천 개수를 표시하는 더보기 버튼이다.
  @IBOutlet private weak var moreRecommendationsButton: UIButton!
  /// 일반 검색 결과에서 분리되더라도 보관할 추천 목록 하단 뷰다.
  @IBOutlet private var moreRecommendationsFooter: UIView!

  /// AI 추천 결과에서 적용한 조건을 다시 편집하는 버튼이다.
  @IBOutlet private weak var sheetConditionsButton: UIButton!

  /// 길찾기에서 전달한 검색어다.
  var endpointQuery: String?
  /// 메인 지도 검색과 독립된 장소 조회 동작이다.
  var loadEndpoints: (() async throws -> [Place])?
  /// 장소 상세 대신 선택한 경로 지점을 전달한다.
  var onEndpoint: ((Place) -> Void)?
  /// 검색어 입력으로 복귀할 때 사용할 동작이다.
  var closeEndpoints: (() -> Void)?
  /// 목록을 닫을 때 취소할 조회 작업이다.
  private var endpointTask: Task<Void, Never>?

  /// 지도와 공유하는 검색 상태다.
  var viewModel: MainMapViewModel!
  /// 시트 전환과 장소 선택을 처리한다.
  weak var coordinator: MainMapCoordinator?

  /// 결과 목록에 현재 표시 중인 장소.
  private var renderedPlaces: [Place] = []
  /// 각 결과 행의 저장 상태를 표시하는 데 사용할 즐겨찾기 목록이다.
  private var savedFavorites: [FavoritePlace] = []
  /// 장소의 즐겨찾기 저장과 취소 결과를 잠시 표시한다.
  private let favoriteToast = FavoriteToast()
  /// 목록에 선택 표시를 한 장소 ID.
  private var renderedSelectedPlaceID: String?
  /// 현재 행을 구성할 때 사용한 검색 모드다.
  private var renderedResultMode: PlaceSearchMode?
  /// 시트가 표시되어 실제 스크롤을 저장할 수 있는지 나타낸다.
  private var recordsScrollOffset = false
  /// 스크롤 위치를 복원하는 중인지 여부.
  private var isRestoringScrollOffset = false

  /// 스토리보드의 목록을 설정하고 현재 결과를 표시한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureTableView()
    if let query = self.endpointQuery {
      self.sheetTitleLabel.text = query
      self.sheetCloseButton.accessibilityHint = "검색어 입력으로 돌아갑니다"
      self.resultsTableView.tableFooterView = nil
      self.loadEndpointRows()
      return
    }
    self.savedFavorites = (try? self.coordinator?.loadFavorites()) ?? []
    self.renderResults()
  }

  /// 실제 시트 크기에 맞춰 목록 스크롤을 복원한다.
  ///
  /// - Parameter animated: 나타날 때 애니메이션을 사용할지 여부.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard self.endpointQuery == nil else { return }
    self.restoreScrollOffset()
    self.recordsScrollOffset = true
  }

  /// 시트를 닫는 동안 일어나는 레이아웃 변경으로 스크롤 위치를 덮어쓰지 않는다.
  ///
  /// - Parameter animated: 화면을 닫을 때 애니메이션을 사용할지 여부.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.endpointTask?.cancel()
    self.recordsScrollOffset = false
  }

  /// 결과 목록을 닫는다.
  ///
  /// - Parameter sender: 닫기 버튼.
  @IBAction private func closeDidTap(_ sender: UIButton) {
    if let close = self.closeEndpoints {
      close()
      return
    }
    self.coordinator?.closeSearchResults()
  }

  /// 현재 추천 조건을 편집한다.
  ///
  /// - Parameter sender: 조건 수정 버튼.
  @IBAction private func conditionsDidTap(_ sender: UIButton) {
    if self.endpointQuery != nil {
      self.loadEndpointRows()
      return
    }
    self.coordinator?.openRecommendationConditions()
  }

  /// 현재 목록의 위치를 유지한 채 남은 추천을 한 번에 펼친다.
  ///
  /// - Parameter sender: 더보기 버튼이다.
  @IBAction private func moreRecommendationsDidTap(_ sender: UIButton) {
    /// 기존 지도 모델에서 펼칠 때 초기화하는 스크롤 위치다.
    let offset = self.resultsTableView.contentOffset.y
    self.viewModel.showMoreRecommendations()
    self.viewModel.resultsScrollOffset = Double(offset)
    self.restoreScrollOffset()
  }

  // MARK: - 길찾기 지점 선택

  /// 추천 버튼 자리에 진행 상태와 재시도를 표시하고 선택 가능한 장소를 불러온다.
  private func loadEndpointRows() {
    guard let load = self.loadEndpoints else { return }
    self.recommendationNoticeLabel.isHidden = true
    self.sheetConditionsButton.isEnabled = false
    self.sheetConditionsButton.setTitle("검색 중…", for: .normal)
    self.endpointTask?.cancel()
    self.endpointTask = Task { [weak self] in
      do {
        /// 서버에서 받은 순서 그대로 표시할 장소다.
        let places = try await load()
        guard let self, !Task.isCancelled else { return }
        self.renderedPlaces = places
        self.resultsTableView.reloadData()
        /// 검색 결과 유무와 선택 방법을 알리는 문구다.
        let title = places.isEmpty ? "검색 결과가 없어요" : "장소 선택 · \(places.count)곳"
        self.sheetConditionsButton.setTitle(title, for: .normal)
      } catch {
        guard let self, !Task.isCancelled else { return }
        self.sheetConditionsButton.isEnabled = true
        self.sheetConditionsButton.setTitle("다시 시도", for: .normal)
        self.recommendationNoticeLabel.isHidden = false
        self.recommendationNoticeLabel.text = (error as? ServiceError)?.userMessage
          ?? "장소를 검색하지 못했어요."
      }
    }
  }

  // MARK: - 검색 결과 목록

  /// 검색 결과 목록의 데이터 소스와 모양을 설정한다.
  private func configureTableView() {
    self.resultsTableView.dataSource = self
    self.resultsTableView.delegate = self
    self.resultsTableView.rowHeight = UITableView.automaticDimension
    self.resultsTableView.estimatedRowHeight = 88
    self.resultsTableView.contentInset.bottom = 12
  }

  /// 결과 목록과 시트의 표시 상태를 갱신한다.
  func renderResults() {
    guard self.isViewLoaded else { return }

    /// 표시할 결과 장소 목록.
    let places = self.viewModel.places
    /// 선택된 장소 ID.
    let selectedID = self.viewModel.selectedPlaceID

    /// 행의 상세 종류와 저장 동작에 사용할 결과 모드다.
    let mode = self.viewModel.resultMode
    if places != self.renderedPlaces || mode != self.renderedResultMode {
      self.renderedPlaces = places
      self.renderedResultMode = mode
      self.renderedSelectedPlaceID = selectedID
      self.reloadResultRows()
    } else if selectedID != self.renderedSelectedPlaceID {
      self.updateSelection(from: self.renderedSelectedPlaceID, to: selectedID)
      self.renderedSelectedPlaceID = selectedID
    }

    self.sheetTitleLabel.text = self.viewModel.resultsTitle
    self.recommendationNoticeLabel.isHidden = !self.viewModel.isShowingRecommendationFallback
    self.scopeLabel.isHidden = !self.viewModel.showsRecommendationPages
    self.renderMoreRecommendations()
    self.sheetConditionsButton.isHidden = mode != .conditions
  }

  /// 지도 모델이 보관한 전체 응답에서 현재 공개된 장소를 제외한 개수를 표시한다.
  private func renderMoreRecommendations() {
    guard self.viewModel.canShowMoreRecommendations else {
      self.resultsTableView.tableFooterView = nil
      return
    }
    /// 재시도 중 이전 결과를 보여줄 때에도 해당 목록의 개수를 사용한다.
    let candidates: [Place]
    switch self.viewModel.searchState {
    case let .results(_, response):
      candidates = response.places
    case let .failed(_, previous?, _):
      candidates = previous
    default:
      self.resultsTableView.tableFooterView = nil
      return
    }
    /// 한 묶음의 최대 표시 수를 반영한 더보기 개수다.
    let remaining = min(candidates.count, RecommendationResultsPage.maximumCount)
      - self.renderedPlaces.count
    self.moreRecommendationsButton.configuration?.title = "더보기 \(remaining)개"
    guard self.resultsTableView.tableFooterView !== self.moreRecommendationsFooter else { return }
    self.moreRecommendationsFooter.frame.size.width = self.resultsTableView.bounds.width
    self.resultsTableView.tableFooterView = self.moreRecommendationsFooter
  }

  /// 선택된 장소가 바뀌면 행 표시를 바꾸고 해당 행으로 스크롤한다.
  ///
  /// - Parameters:
  ///   - oldID: 이전에 선택돼 있던 장소 ID. 없으면 nil이다.
  ///   - newID: 새로 선택된 장소 ID. 없으면 nil이다.
  private func updateSelection(from oldID: String?, to newID: String?) {
    /// 선택 상태가 바뀐 장소 ID 목록.
    let changedIDs = [oldID, newID].compactMap { $0 }
    /// 선택 표시를 바꿀 행의 위치 목록.
    let indexPaths = changedIDs.compactMap { id in
      self.renderedPlaces.firstIndex { $0.id == id }.map { IndexPath(row: $0, section: 0) }
    }
    for indexPath in indexPaths {
      guard let cell = self.resultsTableView.cellForRow(at: indexPath) as? PlaceResultCell else {
        continue
      }
      cell.setMarkerSelected(self.renderedPlaces[indexPath.row].id == newID)
    }
    // 지도에서 마커를 선택하면 같은 장소 행으로 목록을 이동한다.
    if let newID, let row = self.renderedPlaces.firstIndex(where: { $0.id == newID }),
      self.resultsTableView.cellForRow(at: IndexPath(row: row, section: 0)) == nil {
      self.resultsTableView.scrollToRow(
        at: IndexPath(row: row, section: 0),
        at: .middle,
        animated: true
      )
    }
  }

  /// 목록이 새로 배치되는 동안 보관한 스크롤 위치를 덮어쓰지 않고 행을 갱신한다.
  private func reloadResultRows() {
    self.isRestoringScrollOffset = true
    self.resultsTableView.reloadData()
    self.isRestoringScrollOffset = false
    self.restoreScrollOffset()
  }

  /// 선택한 장소의 즐겨찾기 상태를 바꾸고 결과를 안내한다.
  ///
  /// - Parameter place: 즐겨찾기에 추가하거나 삭제할 장소.
  private func toggleFavorite(_ place: Place) {
    do {
      guard let saved = try self.coordinator?.toggleFavorite(place) else { return }
      self.savedFavorites.removeAll { $0.place.id == place.id }
      if saved {
        /// 목록을 다시 스크롤할 때 사용할 저장 항목이다.
        let favorite = FavoritePlace(place: place, recommendation: place.recommendation)
        self.savedFavorites.append(favorite)
      }

      // 목록을 다시 배치하면 자동으로 계산한 행 높이가 달라져 스크롤이 움직인다.
      for indexPath in self.resultsTableView.indexPathsForVisibleRows ?? [] {
        /// 같은 장소를 표시하는 행의 저장 상태만 갱신한다.
        let candidate = self.renderedPlaces[indexPath.row]
        guard candidate.id == place.id else { continue }
        /// 현재 화면에 표시된 장소 행이다.
        let cell = self.resultsTableView.cellForRow(at: indexPath) as? PlaceResultCell
        cell?.showFavorite(isSaved: self.savedFavorites.contains { $0.includes(candidate) })
      }
      self.favoriteToast.show(saved: saved, in: self.view)
    } catch {
      /// 저장소에서 변경에 실패했을 때 표시하는 안내다.
      let alert = UIAlertController(
        title: "즐겨찾기를 변경하지 못했어요",
        message: nil,
        preferredStyle: .alert
      )
      alert.addAction(UIAlertAction(title: "확인", style: .default))
      self.present(alert, animated: true)
    }
  }

  /// 결과 목록의 스크롤 위치를 ViewModel에 보관한 값으로 되돌린다.
  private func restoreScrollOffset() {
    guard self.resultsTableView.window != nil else { return }
    self.isRestoringScrollOffset = true
    defer { self.isRestoringScrollOffset = false }
    self.resultsTableView.layoutIfNeeded()
    /// 복원할 스크롤 위치.
    let offset = CGPoint(x: 0, y: self.viewModel.resultsScrollOffset)
    /// 스크롤할 수 있는 최대 위치.
    let maxOffset = max(
      self.resultsTableView.contentSize.height - self.resultsTableView.bounds.height
        + self.resultsTableView.adjustedContentInset.bottom,
      -self.resultsTableView.adjustedContentInset.top
    )
    /// 목록 상단까지 내릴 수 있는 최소 스크롤 위치다.
    let minOffset = -self.resultsTableView.adjustedContentInset.top
    self.resultsTableView.setContentOffset(
      CGPoint(x: 0, y: max(minOffset, min(offset.y, maxOffset))),
      animated: false
    )
  }
}

// MARK: - UITableViewDataSource

/// 결과 시트 목록에 장소 행을 공급한다.
extension SearchResultsViewController: UITableViewDataSource {
  /// 결과 목록의 행 수를 돌려준다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - section: 행 수를 구할 섹션 번호.
  /// - Returns: 표시할 장소 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.renderedPlaces.count
  }

  /// 결과 목록의 행에 장소를 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  /// - Returns: 장소를 표시한 행.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard let cell = tableView.dequeueReusableCell(
      withIdentifier: PlaceResultCell.reuseIdentifier,
      for: indexPath
    ) as? PlaceResultCell else {
      return UITableViewCell()
    }
    /// 행에 표시할 장소.
    let place = self.renderedPlaces[indexPath.row]
    if self.endpointQuery != nil {
      cell.configure(
        with: place,
        isSelected: false,
        isSaved: false,
        onFavorite: nil
      )
      cell.accessoryType = .disclosureIndicator
      cell.accessibilityHint = "길찾기 지점으로 선택합니다"
      return cell
    }
    cell.configure(
      with: place,
      number: self.viewModel.showsRecommendationPages ? indexPath.row + 1 : nil,
      context: self.viewModel.recommendationContext(for: place),
      isSelected: place.id == self.viewModel.selectedPlaceID,
      isSaved: self.savedFavorites.contains { $0.includes(place) },
      onFavorite: { [weak self] in self?.toggleFavorite(place) }
    )
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 결과 시트 목록의 선택과 스크롤 이벤트를 처리한다.
extension SearchResultsViewController: UITableViewDelegate {
  /// 선택한 장소의 상세 화면을 연다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    if let select = self.onEndpoint {
      select(self.renderedPlaces[indexPath.row])
      return
    }
    /// 상세에서 복귀할 때 같은 장소를 선택할 수 있도록 지도에 전달한다.
    let place = self.renderedPlaces[indexPath.row]
    self.viewModel.selectPlace(id: place.id)
    self.coordinator?.openPlace(
      place,
      mode: self.viewModel.resultMode ?? .keyword
    )
  }

  /// 결과 목록의 스크롤 위치를 ViewModel에 보관한다.
  ///
  /// - Parameter scrollView: 스크롤이 일어난 스크롤 뷰.
  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard scrollView === self.resultsTableView, self.recordsScrollOffset,
      self.viewModel.isResultsSheetVisible,
      !self.isRestoringScrollOffset, !self.viewModel.isRouteActive else {
      return
    }
    self.viewModel.resultsScrollOffset = Double(scrollView.contentOffset.y)
  }
}
