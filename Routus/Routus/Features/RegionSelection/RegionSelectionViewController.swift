import UIKit

/// 검색 기준 지역 선택 시트 (S1-5). 동네나 역을 검색해 기준 지역을 정한다.
final class RegionSelectionViewController: UIViewController {
  private enum Metric {
    static let debounceNanoseconds: UInt64 = 400_000_000
  }

  // MARK: Outlets

  @IBOutlet private weak var searchTextField: UITextField!
  @IBOutlet private weak var resultsTableView: UITableView!
  @IBOutlet private weak var messageLabel: UILabel!
  @IBOutlet private weak var loadingSpinner: UIActivityIndicatorView!

  // MARK: Dependencies

  var regionSearchService: RegionSearchService!
  var onSelect: ((SearchRegion) -> Void)?
  var onClose: (() -> Void)?

  // MARK: State

  private var regions: [SearchRegion] = []
  private var searchTask: Task<Void, Never>?
  private var searchGeneration = 0

  deinit {
    self.searchTask?.cancel()
  }

  // MARK: Lifecycle

  override func viewDidLoad() {
    super.viewDidLoad()
    self.searchTextField.delegate = self
    self.searchTextField.addTarget(
      self,
      action: #selector(self.queryDidChange(_:)),
      for: .editingChanged
    )

    self.resultsTableView.dataSource = self
    self.resultsTableView.delegate = self
    self.resultsTableView.rowHeight = UITableView.automaticDimension
    self.resultsTableView.estimatedRowHeight = 64
    self.resultsTableView.keyboardDismissMode = .onDrag

    self.loadingSpinner.stopAnimating()
    self.showMessage("동네나 역 이름으로 검색해 보세요")
  }

  // MARK: Actions

  @IBAction private func closeButtonDidTap(_ sender: UIButton) {
    self.onClose?()
  }

  @objc private func queryDidChange(_ textField: UITextField) {
    self.search(for: textField.text ?? "")
  }

  // MARK: Search

  /// 입력이 멈춘 뒤 검색한다. 새 입력이 오면 이전 요청의 응답은 버린다.
  private func search(for rawQuery: String) {
    self.searchTask?.cancel()
    self.searchGeneration += 1
    let generation = self.searchGeneration

    let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else {
      self.regions = []
      self.resultsTableView.reloadData()
      self.loadingSpinner.stopAnimating()
      self.showMessage("동네나 역 이름으로 검색해 보세요")
      return
    }

    self.messageLabel.isHidden = true
    self.loadingSpinner.startAnimating()

    self.searchTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: Metric.debounceNanoseconds)
      guard let self = self, !Task.isCancelled else {
        return
      }
      do {
        let found = try await self.regionSearchService.searchRegions(matching: query)
        self.finish(generation: generation, regions: found, errorMessage: nil)
      } catch is CancellationError {
        return
      } catch {
        let message = (error as? ServiceError)?.userMessage ?? "지역을 검색하지 못했어요"
        self.finish(generation: generation, regions: [], errorMessage: message)
      }
    }
  }

  private func finish(generation: Int, regions: [SearchRegion], errorMessage: String?) {
    guard generation == self.searchGeneration else {
      return
    }
    self.loadingSpinner.stopAnimating()
    self.regions = regions
    self.resultsTableView.reloadData()
    if let errorMessage = errorMessage {
      self.showMessage(errorMessage)
    } else if regions.isEmpty {
      self.showMessage("검색 결과가 없어요. 다른 이름으로 검색해 보세요.")
    } else {
      self.messageLabel.isHidden = true
    }
  }

  private func showMessage(_ message: String) {
    self.messageLabel.text = message
    self.messageLabel.isHidden = false
  }
}

// MARK: - UITextFieldDelegate

extension RegionSelectionViewController: UITextFieldDelegate {
  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    textField.resignFirstResponder()
    return true
  }
}

// MARK: - UITableViewDataSource

extension RegionSelectionViewController: UITableViewDataSource {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.regions.count
  }

  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard let cell = tableView.dequeueReusableCell(
      withIdentifier: RegionCell.reuseIdentifier,
      for: indexPath
    ) as? RegionCell else {
      return UITableViewCell()
    }
    cell.configure(with: self.regions[indexPath.row])
    return cell
  }
}

// MARK: - UITableViewDelegate

extension RegionSelectionViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.onSelect?(self.regions[indexPath.row])
  }
}
