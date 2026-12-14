import UIKit

final class RecommendationResultsPreviewViewController: UIViewController {
  @IBOutlet private weak var tableView: UITableView!

  var places: [Place] = []
  var onSelectPlace: ((Place) -> Void)?

  override func viewDidLoad() {
    super.viewDidLoad()
    self.navigationItem.title = "AI 추천 결과"
    self.navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .close,
      primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
    )
    self.tableView.dataSource = self
    self.tableView.delegate = self
  }
}

// MARK: - UITableViewDataSource

extension RecommendationResultsPreviewViewController: UITableViewDataSource {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.places.count
  }

  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "RecommendationPreviewCell",
                                             for: indexPath)
    if let cell = cell as? RecommendationPreviewCell {
      cell.configure(with: self.places[indexPath.row])
    }
    return cell
  }
}

// MARK: - UITableViewDelegate

extension RecommendationResultsPreviewViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    let place = self.places[indexPath.row]
    let onSelectPlace = self.onSelectPlace
    self.dismiss(animated: true) { onSelectPlace?(place) }
  }
}
