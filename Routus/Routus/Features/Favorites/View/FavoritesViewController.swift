import UIKit

/// 저장 장소를 카테고리별로 표시하고 목록 편집을 처리한다.
final class FavoritesViewController: UIViewController {
  /// 즐겨찾기 장소 목록을 표시한다.
  @IBOutlet private weak var tableView: UITableView!
  /// 가로로 스크롤할 카테고리 필터를 표시한다.
  @IBOutlet private weak var categoryView: UICollectionView!
  /// 즐겨찾기가 비었거나 조회에 실패하면 캐릭터와 문구를 함께 표시한다.
  @IBOutlet private weak var statusStack: UIStackView!
  /// 빈 목록에는 하트를, 조회 실패에는 공구를 든 탐험가를 표시한다.
  @IBOutlet private weak var statusExplorer: UIImageView!
  /// 빈 목록이나 조회 실패를 안내한다.
  @IBOutlet private weak var statusLabel: UILabel!
  /// 목록 편집을 시작하거나 끝낸다.
  @IBOutlet private weak var editButton: UIButton!
  /// 선택 개수와 삭제 동작을 담는 하단 영역이다.
  @IBOutlet private weak var editingBar: UIView!
  /// 편집 중 선택한 장소 수를 표시한다.
  @IBOutlet private weak var selectionLabel: UILabel!
  /// 선택한 장소를 삭제한다.
  @IBOutlet private weak var deleteButton: UIButton!

  /// 즐겨찾기 목록과 편집 상태를 관리한다.
  var viewModel: FavoritesViewModel?
  /// 선택한 장소를 공통 상세 화면에 연결하는 코디네이터다.
  weak var coordinator: MainMapCoordinator?
  /// 독립 미리보기에서 공용 장소 상세에 샘플 저장소를 연결한다.
  var preparePreviewDetail: ((PlaceDetailViewController, Place) -> Void)?

  /// 현재 필터를 적용해 표시할 즐겨찾기다.
  private var favorites: [FavoritePlace] { self.viewModel?.visibleFavorites ?? [] }
  /// 전체 항목을 포함해 표시할 카테고리 목록이다.
  private var categories: [String?] { self.viewModel?.categories ?? [nil] }

  /// 일반 모드에서 선택한 장소를 스토리보드의 공통 상세로 전달한다.
  ///
  /// - Parameter place: 즐겨찾기 목록에서 선택한 장소다.
  func showPlaceDetail(for place: Place) {
    self.performSegue(withIdentifier: "ShowFavoritePlaceDetail", sender: place)
  }

  /// 장소 상세가 열린 탭에서 돌아올 수 있도록 선택한 장소와 공용 저장 동작을 전달한다.
  ///
  /// - Parameters:
  ///   - segue: 준비 중인 스토리보드 화면 전환이다.
  ///   - sender: 즐겨찾기에서 선택한 장소다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard
      segue.identifier == "ShowFavoritePlaceDetail",
      let detail = segue.destination as? PlaceDetailViewController,
      let place = sender as? Place
    else {
      return
    }

    if let coordinator = self.coordinator {
      coordinator.configurePlaceDetail(detail, place: place)
    } else {
      self.preparePreviewDetail?(detail, place)
    }
  }

  /// 저장 장소 범위로 조건 화면을 여는 버튼이다.
  @IBOutlet private weak var savedButton: UIButton!
  /// 신규 요청을 지원하는 지도 또는 미리보기에서만 연결한다.
  var onRequestSavedPlaces: (([String]) -> Void)?

  /// 현재 탭의 필터와 관계없이 모든 저장 장소를 대상으로 전달한다.
  @IBAction private func requestSavedPlaces() {
    do {
      try self.viewModel?.reload()
      self.refreshViews()
      guard let ids = self.viewModel?.savedPlaceIDs, !ids.isEmpty else { return }

      self.onRequestSavedPlaces?(ids)
    } catch {
      self.refreshViews(error: "즐겨찾기를 불러오지 못했어요")
    }
  }

  /// 필터와 목록 및 편집 버튼을 초기화한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.refreshViews()
  }

  /// 화면이 나타날 때 저장소를 다시 읽어 목록을 갱신한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
    guard
      self.viewModel != nil
    else {
      self.refreshViews(error: "즐겨찾기를 불러오지 못했어요")
      return
    }

    do {
      try self.viewModel?.reload()
      self.refreshViews()
    } catch {
      self.refreshViews(error: "즐겨찾기를 불러오지 못했어요")
    }
  }

  /// 다른 화면으로 이동할 때 내비게이션 바 표시를 복원한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 여부.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if self.navigationController?.topViewController !== self {
      self.navigationController?.setNavigationBarHidden(false, animated: animated)
    }
  }

  /// 편집을 시작하기 전에 목록을 갱신하고 편집 상태를 전환한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func editButtonDidTap(_ sender: UIButton) {
    guard self.viewModel != nil else { return }

    if self.viewModel?.isEditing == false {
      do {
        try self.viewModel?.reload()
      } catch {
        self.showRoutusMessage("즐겨찾기를 불러오지 못했어요")
        return
      }
    }
    self.viewModel?.toggleEditing()
    self.refreshViews()
  }

  /// 편집 중 선택한 장소들을 삭제한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func deleteButtonDidTap(_ sender: UIButton) {
    guard let selectedIDs = self.viewModel?.selectedIDs else { return }

    self.delete(selectedIDs)
  }

  /// 삭제 결과를 전달하고 남은 목록을 표시한다.
  ///
  /// - Parameters:
  ///   - placeIDs: 삭제할 장소의 고유 식별자 집합.
  ///   - completion: 스와이프 동작에 삭제 성공 여부를 전달하는 클로저.
  private func delete(_ placeIDs: Set<String>, completion: ((Bool) -> Void)? = nil) {
    do {
      /// 저장소에서 요청한 삭제를 수행했는지 나타낸다.
      let deleted = try self.viewModel?.delete(placeIDs) ?? false
      completion?(deleted)
      if deleted {
        self.refreshViews()
      }
    } catch {
      completion?(false)
      self.showRoutusMessage("장소를 삭제하지 못했어요")
    }
  }

  /// 현재 필터에 맞춰 목록과 상태 안내를 다시 표시한다.
  ///
  /// - Parameters:
  ///   - error: 조회가 실패했을 때 표시할 안내 문구.
  ///   - reloadsCategories: 카테고리 셀을 다시 불러올지 여부.
  private func refreshViews(error: String? = nil, reloadsCategories: Bool = true) {
    self.refreshEditingControls()
    if error != nil {
      self.savedButton.isHidden = true
    }

    self.statusStack.isHidden = error == nil && !self.favorites.isEmpty
    self.statusExplorer.image = UIImage(
      named: error == nil ? "explorer-favorites-empty" : "explorer-error"
    )
    self.statusLabel.text = error ?? (self.viewModel?.category == nil
      ? "아직 저장한 장소가 없어요\n장소의 하트를 눌러 저장해 보세요."
      : "이 카테고리에 저장한 장소가 없어요")

    if reloadsCategories {
      self.categoryView.reloadData()
    }
    self.tableView.reloadData()
  }

  /// 선택 수와 편집 상태에 맞춰 버튼을 갱신한다.
  private func refreshEditingControls() {
    /// 현재 목록이 편집 모드인지 나타낸다.
    let isEditing = self.viewModel?.isEditing ?? false
    /// 삭제할 대상으로 선택한 장소 수다.
    let count = self.viewModel?.selectedIDs.count ?? 0
    /// 편집 모드에 따라 표시할 버튼 제목이다.
    let title = isEditing ? "완료" : "편집"
    self.editButton.setTitle(title, for: .normal)
    self.editButton.configuration?.title = title
    self.editButton.isEnabled = isEditing || (self.viewModel?.canEdit ?? false)
    self.savedButton.isHidden = isEditing || self.onRequestSavedPlaces == nil
      || self.viewModel?.favorites.isEmpty != false
    self.editingBar.isHidden = !isEditing
    self.selectionLabel.text = "선택 \(count)개"
    self.deleteButton.isEnabled = count > 0
  }
}

// MARK: - UITableViewDataSource

/// 필터가 적용된 즐겨찾기 목록을 테이블에 제공한다.
extension FavoritesViewController: UITableViewDataSource {
  /// 선택한 카테고리의 장소 수를 구한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - section: 항목 수를 조회할 섹션 번호.
  /// - Returns: 표시할 행 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.favorites.count
  }

  /// 해당 행의 장소와 편집 상태를 셀에 채운다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  /// - Returns: 요청한 위치의 장소를 표시할 셀.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    /// 목록에서 재사용할 장소 셀이다.
    let cell = tableView.dequeueReusableCell(withIdentifier: "FavoritePlaceCell", for: indexPath)
    if let cell = cell as? FavoritePlaceCell {
      /// 해당 행에 표시할 즐겨찾기다.
      let favorite = self.favorites[indexPath.row]
      cell.configure(
        favorite,
        isEditing: self.viewModel?.isEditing ?? false,
        isMarked: self.viewModel?.selectedIDs.contains(favorite.place.id) ?? false
      )
    }
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 행 선택과 스와이프 삭제를 처리한다.
extension FavoritesViewController: UITableViewDelegate {
  /// 일반 모드에서는 상세를 열고 편집 중에는 삭제 대상의 선택을 전환한다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard self.favorites.indices.contains(indexPath.row) else { return }

    /// 사용자가 누른 행의 장소다.
    let place = self.favorites[indexPath.row].place
    guard
      self.viewModel?.isEditing == true
    else {
      if let coordinator = self.coordinator {
        coordinator.openPlace(place, mode: .keyword)
      } else if self.preparePreviewDetail != nil {
        self.showPlaceDetail(for: place)
      }
      return
    }

    self.viewModel?.toggleSelection(place.id)
    /// 체크 표시를 갱신할 현재 셀이다.
    let cell = tableView.cellForRow(at: indexPath) as? FavoritePlaceCell
    /// 해당 장소가 삭제 대상으로 선택되었는지 나타낸다.
    let isMarked = self.viewModel?.selectedIDs.contains(place.id) ?? false
    cell?.showSelection(isEditing: true, isMarked: isMarked)
    self.refreshEditingControls()
  }

  /// 편집 모드 밖에서 장소 하나를 삭제할 스와이프 동작을 만든다.
  ///
  /// - Parameters:
  ///   - tableView: 장소 목록을 표시하는 테이블 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  /// - Returns: 삭제 동작 설정. 편집 중이거나 삭제할 수 없으면 nil.
  func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    guard self.viewModel?.isEditing == false, self.viewModel?.canEdit == true else { return nil }

    /// 스와이프 시점에 삭제할 장소의 식별자다.
    let placeID = self.favorites[indexPath.row].place.id

    /// 장소 하나를 삭제하는 스와이프 동작이다.
    let delete = UIContextualAction(style: .destructive, title: "삭제") { [weak self] _, _, done in
      guard
        let self
      else {
        done(false)
        return
      }

      self.delete([placeID], completion: done)
    }

    delete.image = UIImage(systemName: "trash")
    /// 행에 제공할 스와이프 동작 설정이다.
    let configuration = UISwipeActionsConfiguration(actions: [delete])
    configuration.performsFirstActionWithFullSwipe = false
    return configuration
  }
}

// MARK: - UICollectionViewDataSource

/// 즐겨찾기 카테고리를 필터 셀로 제공한다.
extension FavoritesViewController: UICollectionViewDataSource {
  /// 전체 필터를 포함한 카테고리 수를 구한다.
  ///
  /// - Parameters:
  ///   - collectionView: 카테고리 필터를 표시하는 컬렉션 뷰.
  ///   - section: 항목 수를 조회할 섹션 번호.
  /// - Returns: 필터 항목 수.
  func collectionView(
    _ collectionView: UICollectionView,
    numberOfItemsInSection section: Int
  ) -> Int {
    self.categories.count
  }

  /// 필터 셀에 이름과 활성 상태를 표시한다.
  ///
  /// - Parameters:
  ///   - collectionView: 카테고리 필터를 표시하는 컬렉션 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  /// - Returns: 요청한 카테고리를 표시할 필터 셀.
  func collectionView(
    _ collectionView: UICollectionView,
    cellForItemAt indexPath: IndexPath
  ) -> UICollectionViewCell {
    /// 카테고리 표시용 재사용 셀이다.
    let cell = collectionView.dequeueReusableCell(
      withReuseIdentifier: "FavoritesCategoryCell",
      for: indexPath
    )

    if let cell = cell as? FavoritesCategoryCell {
      /// 해당 위치에 표시할 카테고리다.
      let category = self.categories[indexPath.item]
      cell.configure(title: category ?? "전체", isActive: category == self.viewModel?.category)
    }
    return cell
  }
}

// MARK: - UICollectionViewDelegate

/// 사용자가 선택한 카테고리를 목록에 적용한다.
extension FavoritesViewController: UICollectionViewDelegate {
  /// 선택한 필터를 적용하고 목록을 처음으로 이동한다.
  ///
  /// - Parameters:
  ///   - collectionView: 카테고리 필터를 표시하는 컬렉션 뷰.
  ///   - indexPath: 대상 항목의 섹션과 위치.
  func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
    guard
      let previousIndex = self.categories.firstIndex(of: self.viewModel?.category),
      previousIndex != indexPath.item,
      self.categories.indices.contains(indexPath.item)
    else {
      return
    }

    /// 화면 상태를 변경하기 전에 읽어 둔 카테고리다.
    let category = self.categories[indexPath.item]
    self.viewModel?.selectCategory(category)
    for item in [previousIndex, indexPath.item] {
      guard
        let cell = collectionView.cellForItem(at: IndexPath(item: item, section: 0))
          as? FavoritesCategoryCell
      else {
        continue
      }

      cell.configure(
        title: self.categories[item] ?? "전체",
        isActive: item == indexPath.item,
        animated: true
      )
    }
    if UIAccessibility.isReduceMotionEnabled {
      self.refreshViews(reloadsCategories: false)
      self.tableView.setContentOffset(.zero, animated: false)
    } else {
      UIView.transition(
        with: self.tableView,
        duration: 0.22,
        options: [.transitionCrossDissolve, .beginFromCurrentState, .allowUserInteraction]
      ) {
        self.refreshViews(reloadsCategories: false)
        self.tableView.setContentOffset(.zero, animated: false)
      }
    }
  }
}
