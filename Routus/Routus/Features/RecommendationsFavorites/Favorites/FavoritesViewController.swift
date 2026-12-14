import UIKit

final class FavoritesViewController: UIViewController {
  @IBOutlet private weak var tableView: UITableView!
  @IBOutlet private weak var statusLabel: UILabel!

  var viewModel: FavoritesViewModel?
  var onSelectPlace: ((Place, PlaceSearchMode) -> Void)?
  private var favorites: [FavoritePlace] = []

  override func viewDidLoad() {
    super.viewDidLoad()
    self.navigationItem.title = "즐겨찾기"
    self.tableView.dataSource = self
    self.tableView.delegate = self
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.reloadFavorites()
  }

  private func reloadFavorites() {
    do {
      self.favorites = try self.viewModel?.load() ?? []
      self.statusLabel.text = "아직 저장한 장소가 없어요"
    } catch {
      self.favorites = []
      self.statusLabel.text = "즐겨찾기를 불러오지 못했어요"
    }
    self.statusLabel.isHidden = !self.favorites.isEmpty
    self.tableView.reloadData()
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
      cell.configure(self.favorites[indexPath.row])
    }
    return cell
  }
}

// MARK: - UITableViewDelegate

extension FavoritesViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.onSelectPlace?(self.favorites[indexPath.row].place, .keyword)
  }
}
