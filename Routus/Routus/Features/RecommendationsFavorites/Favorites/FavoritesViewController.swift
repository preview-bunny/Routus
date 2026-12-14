import UIKit

final class FavoritesViewController: UIViewController {
  @IBOutlet private weak var tableView: UITableView!
  @IBOutlet private weak var categoryView: UICollectionView!
  @IBOutlet private weak var statusLabel: UILabel!
  @IBOutlet private weak var editButton: UIButton!
  @IBOutlet private weak var editingBar: UIView!
  @IBOutlet private weak var selectionLabel: UILabel!
  @IBOutlet private weak var deleteButton: UIButton!

  var viewModel: FavoritesViewModel?
  var onSelectPlace: ((Place, PlaceSearchMode) -> Void)?

  private var favorites: [FavoritePlace] { self.viewModel?.visibleFavorites ?? [] }
  private var categories: [String?] { self.viewModel?.categories ?? [nil] }

  override func viewDidLoad() {
    super.viewDidLoad()
    self.view.backgroundColor = .recommendationCanvas
    var edit = UIButton.Configuration.glass()
    edit.baseForegroundColor = .recommendationTint
    self.editButton.configuration = edit
    var delete = UIButton.Configuration.prominentGlass()
    delete.title = "삭제"
    delete.image = UIImage(systemName: "trash")
    delete.imagePadding = 6
    delete.baseBackgroundColor = .systemRed
    self.deleteButton.configuration = delete
    self.tableView.dataSource = self
    self.tableView.delegate = self
    self.categoryView.dataSource = self
    self.categoryView.delegate = self
    self.refreshViews()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
    do {
      try self.viewModel?.reload()
      self.refreshViews()
    } catch {
      self.refreshViews(error: "즐겨찾기를 불러오지 못했어요")
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    if self.navigationController?.topViewController !== self {
      self.navigationController?.setNavigationBarHidden(false, animated: animated)
    }
  }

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

  @IBAction private func deleteButtonDidTap(_ sender: UIButton) {
    guard let selectedIDs = self.viewModel?.selectedIDs else { return }
    self.delete(selectedIDs)
  }

  private func delete(_ placeIDs: Set<String>, completion: ((Bool) -> Void)? = nil) {
    do {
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

  private func refreshViews(error: String? = nil) {
    self.refreshEditingControls()
    self.statusLabel.isHidden = error == nil && !self.favorites.isEmpty
    self.statusLabel.text = error ?? (self.viewModel?.category == nil
      ? "아직 저장한 장소가 없어요"
      : "이 카테고리에 저장한 장소가 없어요")
    self.categoryView.reloadData()
    self.tableView.reloadData()
  }

  private func refreshEditingControls() {
    let isEditing = self.viewModel?.isEditing ?? false
    let count = self.viewModel?.selectedIDs.count ?? 0
    let title = isEditing ? "완료" : "편집"
    self.editButton.setTitle(title, for: .normal)
    self.editButton.configuration?.title = title
    self.editButton.isEnabled = isEditing || (self.viewModel?.canEdit ?? false)
    self.editingBar.isHidden = !isEditing
    self.selectionLabel.text = "선택 \(count)개"
    self.deleteButton.isEnabled = count > 0
  }
}

// MARK: - UITableViewDataSource

extension FavoritesViewController: UITableViewDataSource {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.favorites.count
  }

  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "FavoritePlaceCell", for: indexPath)
    if let cell = cell as? FavoritePlaceCell {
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

extension FavoritesViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    let place = self.favorites[indexPath.row].place
    if self.viewModel?.isEditing == true {
      self.viewModel?.toggleSelection(place.id)
      let cell = tableView.cellForRow(at: indexPath) as? FavoritePlaceCell
      let isMarked = self.viewModel?.selectedIDs.contains(place.id) ?? false
      cell?.showSelection(isEditing: true, isMarked: isMarked)
      self.refreshEditingControls()
    } else {
      self.onSelectPlace?(place, .keyword)
    }
  }

  func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    guard self.viewModel?.isEditing == false, self.viewModel?.canEdit == true else { return nil }
    let placeID = self.favorites[indexPath.row].place.id
    let delete = UIContextualAction(style: .destructive, title: "삭제") { [weak self] _, _, done in
      guard let self else {
        done(false)
        return
      }
      self.delete([placeID], completion: done)
    }
    delete.image = UIImage(systemName: "trash")
    let configuration = UISwipeActionsConfiguration(actions: [delete])
    configuration.performsFirstActionWithFullSwipe = false
    return configuration
  }
}

// MARK: - UICollectionViewDataSource

extension FavoritesViewController: UICollectionViewDataSource {
  func collectionView(
    _ collectionView: UICollectionView,
    numberOfItemsInSection section: Int
  ) -> Int {
    self.categories.count
  }

  func collectionView(
    _ collectionView: UICollectionView,
    cellForItemAt indexPath: IndexPath
  ) -> UICollectionViewCell {
    let cell = collectionView.dequeueReusableCell(
      withReuseIdentifier: "FavoritesCategoryCell",
      for: indexPath
    )
    if let cell = cell as? FavoritesCategoryCell {
      let category = self.categories[indexPath.item]
      cell.configure(title: category ?? "전체", isActive: category == self.viewModel?.category)
    }
    return cell
  }
}

// MARK: - UICollectionViewDelegate

extension FavoritesViewController: UICollectionViewDelegate {
  func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
    let category = self.categories[indexPath.item]
    self.viewModel?.selectCategory(category)
    self.refreshViews()
    self.tableView.setContentOffset(.zero, animated: false)
  }
}
