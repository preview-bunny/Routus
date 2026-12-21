import UIKit

/// 지도 위에 추천 결과를 페이지 단위로 표시한다.
final class RecommendationResultsPreviewViewController: UIViewController {
  /// 현재 페이지의 추천 장소를 표시한다.
  @IBOutlet private weak var tableView: UITableView!

  /// 현재 검색에서 받은 전체 추천 결과이며 바뀔 때마다 현재 추천 묶음에 반영한다.
  var places: [Place] = [] {
    didSet {
      self.page = RecommendationResultsPage(
        places: self.places,
        deadline: .distantFuture,
        departureAt: Date(),
        isExpanded: self.page.isExpanded && !self.places.isEmpty
      )
    }
  }
  /// 숨긴 장소와 남은 후보를 지도에 반영한다.
  var onDismissPlace: ((Place, [Place]) throws -> Void)?
  /// 선택한 결과를 추천 상세로 전달한다.
  var onSelectPlace: ((Place) -> Void)?
  /// 목록에서 장소를 저장하거나 취소할 때 사용하는 저장소다.
  var store: FavoritesEditingStore!
  /// 현재 즐겨찾기에 저장된 장소 식별자다.
  private var savedIDs: Set<String> = []
  /// 현재 표시하는 추천 묶음이다.
  private var page = RecommendationResultsPage()

  /// 즐겨찾기 변경 결과를 표시하는 안내다.
  private let favoriteToast = FavoriteToast()

  /// 현재 페이지에서 볼 수 있는 추천 장소들이다.
  private var visiblePlaces: [Place] {
    self.page.visiblePlaces
  }

  /// 다음 묶음이 없으면 버튼과 하단 여백을 함께 제거한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    if !self.page.canExpand {
      self.tableView.tableFooterView = nil
    }
  }

  /// 즐겨찾기 저장 상태를 다시 읽어 목록의 하트를 갱신한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)

    do {
      self.savedIDs = Set(try self.store.loadFavorites().map { $0.place.id })
      self.tableView.reloadData()
    } catch {
      self.showRoutusMessage("즐겨찾기를 불러오지 못했어요")
    }
  }

  /// 첫 노출에만 행을 움직이며 보조 기술 사용 시 기본 목록을 유지한다.
  ///
  /// - Parameter animated: 화면이 애니메이션으로 표시됐는지 나타낸다.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    /// 미리보기 설치 단위로 기억하는 최초 안내 여부다.
    let key = "routus.preview.didShowDismissHint"
    guard
      self.onDismissPlace != nil,
      !self.places.isEmpty,
      !UserDefaults.standard.bool(forKey: key),
      !UIAccessibility.isReduceMotionEnabled,
      !UIAccessibility.isVoiceOverRunning,
      !self.tableView.isTracking,
      !self.tableView.isEditing,
      let cell = self.tableView.cellForRow(at: IndexPath(row: 0, section: 0))
        as? RecommendationPreviewCell
    else {
      return
    }

    cell.showSwipeHint()
    UserDefaults.standard.set(true, forKey: key)
  }

  /// 첫 행의 안내가 화면 복귀 후 다시 보이지 않게 한다.
  ///
  /// - Parameter animated: 화면이 애니메이션으로 사라지는지 나타낸다.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.stopSwipeHint()
  }

  /// 사용자가 조작하기 시작하면 첫 번째 행을 즉시 복원한다.
  private func stopSwipeHint() {
    /// 안내를 표시할 수 있는 첫 행이다.
    let first = self.tableView.cellForRow(at: IndexPath(row: 0, section: 0))
    (first as? RecommendationPreviewCell)?.resetSwipeHint()
  }

  /// 다음 추천 묶음을 표시하고 마지막 묶음 뒤에는 처음으로 돌아간다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func moreButtonDidTap(_ sender: UIButton) {
    guard self.page.canExpand else { return }

    self.page.expand()
    self.tableView.reloadData()
    self.tableView.setContentOffset(.zero, animated: false)
  }

  /// 관심 없음은 즐겨찾기를 유지하며 현재 목록과 지도에서만 장소를 뺀다.
  ///
  /// - Parameter place: 사용자가 숨길 장소다.
  private func hide(_ place: Place) {
    guard
      let onDismissPlace = self.onDismissPlace,
      self.places.contains(where: { $0.id == place.id })
    else {
      return
    }

    self.stopSwipeHint()
    /// 다음 후보가 채워지지 않을 때만 행 하나를 제거하는 전환을 적용한다.
    let before = self.visiblePlaces
    self.places.removeAll { $0.id == place.id }
    if !self.page.canExpand {
      self.tableView.tableFooterView = nil
    }
    if let row = before.firstIndex(where: { $0.id == place.id }),
      self.visiblePlaces.count == before.count - 1 {
      self.tableView.deleteRows(at: [IndexPath(row: row, section: 0)], with: .fade)
    } else {
      self.tableView.reloadData()
    }

    do {
      try onDismissPlace(place, self.places)
    } catch {
      self.showRoutusMessage("장소를 숨겼지만 취향 기록을 저장하지 못했어요.")
      return
    }

    if self.places.isEmpty {
      self.dismiss(animated: true)
    }
  }

  /// 추천 결과 시트를 닫는다.
  @IBAction private func close() {
    self.dismiss(animated: true)
  }
}

// MARK: - UITableViewDataSource

/// 현재 페이지의 추천 결과를 테이블에 제공한다.
extension RecommendationResultsPreviewViewController: UITableViewDataSource {
  /// 현재 페이지의 추천 장소 수를 구한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - section: 항목 수를 조회할 섹션 번호.
  /// - Returns: 표시할 행 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.visiblePlaces.count
  }

  /// 추천 정보와 하트 동작을 해당 행에 연결한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  /// - Returns: 요청한 위치의 장소를 표시할 셀.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    /// 추천 장소를 표시할 재사용 셀이다.
    let cell = tableView.dequeueReusableCell(
      withIdentifier: "RecommendationPreviewCell",
      for: indexPath
    )

    if let cell = cell as? RecommendationPreviewCell {
      /// 현재 결과 행에 대응하는 장소다.
      let place = self.visiblePlaces[indexPath.row]
      cell.configure(with: place)
      cell.onHide = self.onDismissPlace == nil ? nil : { [weak self] in self?.hide(place) }
      cell.displayFavorite(self.savedIDs.contains(place.id))
      cell.onToggleFavorite = { [weak self, weak cell] in
        guard let self else { return }

        do {
          /// 하트 동작 이후의 저장 여부다.
          let saved = try self.store.toggleFavorite(place)
          if saved {
            self.savedIDs.insert(place.id)
          } else {
            self.savedIDs.remove(place.id)
          }
          cell?.displayFavorite(saved)
          self.favoriteToast.show(
            saved: saved,
            in: self.view,
            feedbackView: cell?.favoriteButton
          )
        } catch {
          self.showRoutusMessage("즐겨찾기를 변경하지 못했어요")
        }
      }
    }
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 추천 행 선택을 상세 화면 진입에 연결한다.
extension RecommendationResultsPreviewViewController: UITableViewDelegate {
  /// 목록을 스크롤하기 전에 안내 애니메이션을 중단한다.
  ///
  /// - Parameter scrollView: 사용자가 움직이는 추천 목록이다.
  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
    self.stopSwipeHint()
  }

  /// 행을 왼쪽으로 밀면 저장 상태를 바꾸지 않는 숨김 동작을 제공한다.
  ///
  /// - Parameters:
  ///   - tableView: 추천 결과 표다.
  ///   - indexPath: 숨길 장소가 표시된 행이다.
  /// - Returns: 전체 스와이프로 자동 실행되지 않는 관심 없음 동작이다.
  func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    guard
      self.onDismissPlace != nil,
      self.visiblePlaces.indices.contains(indexPath.row)
    else {
      return nil
    }

    self.stopSwipeHint()
    /// 목록 변경 후에도 처음 선택한 장소만 숨긴다.
    let place = self.visiblePlaces[indexPath.row]

    /// 확인을 위해 사용자가 버튼을 직접 눌러야 한다.
    let hide = UIContextualAction(style: .normal, title: "관심 없음") { [weak self] _, _, done in
      guard
        let self
      else {
        return done(false)
      }

      done(true)
      self.hide(place)
    }

    hide.backgroundColor = UIColor(white: 0.46, alpha: 1)
    /// 끝까지 밀었을 때 실수로 감점되지 않도록 한다.
    let actions = UISwipeActionsConfiguration(actions: [hide])
    actions.performsFirstActionWithFullSwipe = false
    return actions
  }

  /// 사용자가 선택한 결과를 상세 화면에 전달한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    /// 선택한 행에 대응하는 추천 장소다.
    let place = self.visiblePlaces[indexPath.row]
    self.onSelectPlace?(place)
  }
}
