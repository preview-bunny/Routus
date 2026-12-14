import UIKit

final class RecommendationResultsPreviewViewController: UIViewController {
  @IBOutlet private weak var tableView: UITableView!
  @IBOutlet private weak var moreButton: UIButton!

  var places: [Place] = []
  var onSelectPlace: ((Place) -> Void)?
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
      primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
    )
    self.tableView.dataSource = self
    self.tableView.delegate = self
    self.moreButton.configuration?.baseForegroundColor = .recommendationTint
    self.moreButton.configuration?.background.strokeColor = .recommendationTint
    self.moreButton.configuration?.background.strokeWidth = 1
    self.moreButton.isEnabled = self.places.count > self.pageSize
  }

  @IBAction private func moreButtonDidTap(_ sender: UIButton) {
    guard self.places.count > self.pageSize else { return }
    let nextStart = self.pageStart + self.pageSize
    self.pageStart = nextStart < self.places.count ? nextStart : 0
    self.tableView.reloadData()
    self.tableView.setContentOffset(.zero, animated: false)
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
      cell.configure(with: self.visiblePlaces[indexPath.row])
    }
    return cell
  }
}

// MARK: - UITableViewDelegate

extension RecommendationResultsPreviewViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    let place = self.visiblePlaces[indexPath.row]
    let onSelectPlace = self.onSelectPlace
    self.dismiss(animated: true) { onSelectPlace?(place) }
  }
}
