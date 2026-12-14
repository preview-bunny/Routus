import UIKit

final class RecommendationResultsPreviewViewController: UIViewController {
  @IBOutlet private weak var tableView: UITableView!
  @IBOutlet private weak var moreButton: UIButton!

  var places: [Place] = []
  var onSelectPlace: ((Place) -> Void)?
  var store: FavoritesEditingStore!
  private var savedIDs: Set<String> = []
  private var pageStart = 0
  private let pageSize = 3

  private var visiblePlaces: [Place] {
    Array(self.places.dropFirst(self.pageStart).prefix(self.pageSize))
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    self.navigationItem.title = "AI 추천 결과"
    self.view.backgroundColor = .recommendationCanvas
    self.tableView.backgroundColor = .clear
    self.navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .close,
      primaryAction: UIAction { [weak self] _ in self?.close() }
    )
    self.tableView.dataSource = self
    self.tableView.delegate = self
    var more = UIButton.Configuration.glass()
    more.title = "다른 추천 보기"
    more.image = UIImage(systemName: "arrow.clockwise")
    more.imagePadding = 7
    more.baseForegroundColor = .recommendationTint
    self.moreButton.configuration = more
    self.moreButton.isEnabled = self.places.count > self.pageSize
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    do {
      self.savedIDs = Set(try self.store.loadFavorites().map { $0.place.id })
      self.tableView.reloadData()
    } catch {
      self.showRoutusMessage("즐겨찾기를 불러오지 못했어요")
    }
  }

  @IBAction private func moreButtonDidTap(_ sender: UIButton) {
    guard self.places.count > self.pageSize else { return }
    let nextStart = self.pageStart + self.pageSize
    self.pageStart = nextStart < self.places.count ? nextStart : 0
    self.tableView.reloadData()
    self.tableView.setContentOffset(.zero, animated: false)
  }

  private func close() {
    self.dismiss(animated: true)
  }
}

// MARK: - UITableViewDataSource

extension RecommendationResultsPreviewViewController: UITableViewDataSource {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.visiblePlaces.count
  }

  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(
      withIdentifier: "RecommendationPreviewCell",
      for: indexPath
    )
    if let cell = cell as? RecommendationPreviewCell {
      let place = self.visiblePlaces[indexPath.row]
      cell.configure(with: place)
      cell.displayFavorite(self.savedIDs.contains(place.id))
      cell.onToggleFavorite = { [weak self, weak cell] in
        guard let self else { return }
        do {
          let saved = try self.store.toggleFavorite(place)
          if saved {
            self.savedIDs.insert(place.id)
          } else {
            self.savedIDs.remove(place.id)
          }
          cell?.displayFavorite(saved)
        } catch {
          self.showRoutusMessage("즐겨찾기를 변경하지 못했어요")
        }
      }
    }
    return cell
  }
}

// MARK: - UITableViewDelegate

extension RecommendationResultsPreviewViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    let place = self.visiblePlaces[indexPath.row]
    self.onSelectPlace?(place)
  }
}
