import UIKit

/// 장소 검색에서 찾은 지역 후보를 지역 선택 시트에 전달한다.
struct RegionSelectionQuery {
  /// 장소 검색 화면에서 제출한 검색어다.
  let keyword: String
  /// 검색어와 일치한 지역 후보 목록이다.
  let regions: [SearchRegion]
}

/// 검색 기준 지역 선택 시트 (S1-5). 동네나 역을 검색해 기준 지역을 정한다.
final class RegionSelectionViewController: UIViewController {
  /// 지역 검색 입력을 처리하는 데 쓰는 상수다.
  private enum Metric {
    /// 입력이 멈춘 뒤 검색을 시작하기까지 기다리는 시간(나노초).
    static let debounceNanoseconds: UInt64 = 400_000_000
  }

  // MARK: Outlets

  /// 검색 중일 때 도는 로딩 표시.
  /// 안내와 오류를 알리는 문구.
  /// 지역 검색 결과 목록.
  /// 동네나 역 이름을 입력하는 필드.
  @IBOutlet private weak var searchTextField: UITextField!
  @IBOutlet private weak var resultsTableView: UITableView!
  @IBOutlet private weak var messageLabel: UILabel!
  @IBOutlet private weak var loadingSpinner: UIActivityIndicatorView!

  // MARK: Dependencies

  /// 지역 검색 서비스. Coordinator가 전달한다.
  var regionSearchService: RegionSearchService!
  /// 장소 검색에서 이어진 경우에만 미리 보여줄 검색어와 후보 목록이다.
  var initialQuery: RegionSelectionQuery?
  /// 지역을 골랐을 때 호출하는 동작.
  var onSelect: ((SearchRegion) -> Void)?
  /// 시트를 닫을 때 호출하는 동작.
  var onClose: (() -> Void)?

  // MARK: State

  /// 화면에 보여주는 지역 검색 결과.
  private var regions: [SearchRegion] = []
  /// 진행 중인 지역 검색 작업.
  private var searchTask: Task<Void, Never>?
  /// 검색 요청을 구분하는 번호. 최신 요청만 반영하는 데 쓴다.
  private var searchGeneration = 0

  /// 진행 중인 지역 검색을 취소한다.
  deinit {
    self.searchTask?.cancel()
  }

  // MARK: Lifecycle

  /// 화면이 메모리에 로드된 뒤 초기 설정을 한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.resultsTableView.bottomAnchor.constraint(
      lessThanOrEqualTo: self.view.keyboardLayoutGuide.topAnchor
    ).isActive = true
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

    if let initialQuery = self.initialQuery {
      self.searchTextField.text = initialQuery.keyword
      self.finish(
        generation: self.searchGeneration,
        regions: initialQuery.regions,
        errorMessage: nil
      )
      return
    }

    self.loadingSpinner.stopAnimating()
    self.showMessage("동네나 역 이름으로 검색해 보세요")
  }

  // MARK: Actions

  /// 지역 선택 시트를 닫는다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func closeButtonDidTap(_ sender: UIButton) {
    self.onClose?()
  }

  /// 입력이 바뀔 때마다 지역 검색을 예약한다.
  ///
  /// - Parameter textField: 이벤트가 발생한 입력 필드.
  @objc private func queryDidChange(_ textField: UITextField) {
    self.search(for: textField.text ?? "")
  }

  // MARK: Search

  /// 입력이 멈춘 뒤 검색한다. 새 입력이 오면 이전 요청의 응답은 버린다.
  private func search(for rawQuery: String) {
    self.searchTask?.cancel()
    self.searchGeneration += 1
    /// 이번 검색 요청의 번호.
    let generation = self.searchGeneration

    /// 앞뒤 공백을 제거한 검색어.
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
        /// 검색으로 찾은 지역 목록.
        let found = try await self.regionSearchService.searchRegions(matching: query)
        self.finish(generation: generation, regions: found, errorMessage: nil)
      } catch is CancellationError {
        return
      } catch {
        /// 사용자에게 보여줄 오류 메시지.
        let message = (error as? ServiceError)?.userMessage ?? "지역을 검색하지 못했어요"
        self.finish(generation: generation, regions: [], errorMessage: message)
      }
    }
  }

  /// 최신 요청의 지역 검색 결과를 화면에 반영한다.
  ///
  /// - Parameters:
  ///   - generation: 요청을 구분하는 번호. 최신 번호와 다르면 무시한다.
  ///   - regions: 검색으로 찾은 지역 목록.
  ///   - errorMessage: 검색 실패 메시지. 성공이면 nil이다.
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

  /// 목록 대신 안내 문구를 보여준다.
  ///
  /// - Parameter message: 사용자에게 보여줄 메시지.
  private func showMessage(_ message: String) {
    self.messageLabel.text = message
    self.messageLabel.isHidden = false
  }
}

// MARK: - UITextFieldDelegate

/// 지역 검색 입력 필드의 키보드 입력을 처리한다.
extension RegionSelectionViewController: UITextFieldDelegate {
  /// 키보드가 올라오면 검색 결과를 볼 수 있도록 시트를 펼친다.
  ///
  /// - Parameter textField: 편집을 시작한 지역 검색 입력칸이다.
  func textFieldDidBeginEditing(_ textField: UITextField) {
    self.sheetPresentationController?.animateChanges {
      self.sheetPresentationController?.selectedDetentIdentifier = .large
    }
  }

  /// 검색 키를 누르면 키보드를 내린다.
  ///
  /// - Parameter textField: 이벤트가 발생한 입력 필드.
  /// - Returns: 기본 입력 처리를 하려면 true.
  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    textField.resignFirstResponder()
    return true
  }
}

// MARK: - UITableViewDataSource

/// 지역 검색 결과 목록에 행을 공급한다.
extension RegionSelectionViewController: UITableViewDataSource {
  /// 지역 검색 결과 행 수를 돌려준다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - section: 행 수를 구할 섹션 번호.
  /// - Returns: 표시할 지역 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.regions.count
  }

  /// 지역 검색 결과 행에 지역을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  /// - Returns: 지역을 표시한 행.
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

/// 지역 검색 결과 선택을 처리한다.
extension RegionSelectionViewController: UITableViewDelegate {
  /// 선택한 지역을 검색 기준 지역으로 전달한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.onSelect?(self.regions[indexPath.row])
  }
}
