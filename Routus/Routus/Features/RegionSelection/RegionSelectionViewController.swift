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
    /// 손잡이 드래그로 높이를 변경하는 이동 기준(포인트).
    static let dragThreshold: CGFloat = 36
    /// 시트 높이 전환 시간(초).
    static let resizeDuration: TimeInterval = 0.25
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

  /// 화면 하단에 맞닿는 지역 선택 영역이다.
  @IBOutlet private weak var sheetView: UIView!
  /// 중간 높이와 큰 높이를 적용하는 시트 높이 제약이다.
  @IBOutlet private weak var sheetHeightConstraint: NSLayoutConstraint!
  /// 시트 높이를 바꾸는 터치·드래그 영역이다.
  @IBOutlet private weak var sheetHandleButton: UIButton!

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

  /// 시트가 큰 높이로 펼쳐졌는지 나타낸다.
  private var isSheetExpanded = false
  /// 화면 크기가 바뀌었는지 확인할 직전 레이아웃의 최대 시트 높이다.
  private var lastMaximumSheetHeight: CGFloat?

  /// 진행 중인 지역 검색을 취소한다.
  deinit {
    self.searchTask?.cancel()
  }

  // MARK: Lifecycle

  /// 화면이 메모리에 로드된 뒤 초기 설정을 한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.configureSheet()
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

  /// 화면 회전이나 안전 영역 변화에 맞춰 현재 단계의 시트 높이를 다시 계산한다.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    /// 현재 화면에서 시트를 펼칠 수 있는 최대 높이다.
    let maximum = self.maximumSheetHeight
    guard self.lastMaximumSheetHeight != maximum else { return }

    self.lastMaximumSheetHeight = maximum
    self.sheetHeightConstraint.constant = self.sheetHeight(expanded: self.isSheetExpanded)
  }

  // MARK: Sheet

  /// 시트의 위쪽 모서리와 손잡이, 키보드에 맞춘 목록 영역을 설정한다.
  private func configureSheet() {
    self.view.accessibilityViewIsModal = true
    self.sheetView.layer.cornerRadius = BottomSheetTransition.cornerRadius
    self.sheetView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    self.sheetHandleButton.addGestureRecognizer(
      UIPanGestureRecognizer(target: self, action: #selector(self.dragSheetHandle(_:)))
    )
    self.resultsTableView.bottomAnchor.constraint(
      lessThanOrEqualTo: self.view.keyboardLayoutGuide.topAnchor
    ).isActive = true
  }

  /// 상태 표시줄 아래부터 화면 맨 아래까지 사용할 수 있는 높이다.
  private var maximumSheetHeight: CGFloat {
    return max(0, self.view.bounds.height - self.view.safeAreaInsets.top - 12)
  }

  /// 현재 화면 크기에서 시트의 열림 단계에 맞는 높이를 계산한다.
  ///
  /// - Parameter expanded: 큰 높이로 펼칠지 여부다.
  /// - Returns: 화면 하단에서부터 계산한 시트 높이(포인트)다.
  private func sheetHeight(expanded: Bool) -> CGFloat {
    /// 현재 화면에서 사용할 수 있는 최대 시트 높이다.
    let maximum = self.maximumSheetHeight
    return expanded ? maximum : min(maximum, max(260, maximum * 0.52))
  }

  /// 시트를 지정한 높이로 움직인다.
  ///
  /// - Parameter expanded: 큰 높이로 펼칠지 여부다.
  private func setSheetExpanded(_ expanded: Bool) {
    if !expanded {
      self.searchTextField.resignFirstResponder()
    }
    self.isSheetExpanded = expanded
    self.sheetHeightConstraint.constant = self.sheetHeight(expanded: expanded)
    UIView.animate(withDuration: Metric.resizeDuration) {
      self.view.layoutIfNeeded()
    }
  }

  /// 손잡이를 탭하면 중간 높이와 큰 높이 사이를 전환한다.
  ///
  /// - Parameter sender: 시트 높이 전환 버튼이다.
  @IBAction private func toggleSheetHeight(_ sender: UIButton) {
    self.setSheetExpanded(!self.isSheetExpanded)
  }

  /// 손잡이 드래그에 맞춰 시트의 높이를 조정한다.
  ///
  /// - Parameter gesture: 손잡이의 세로 이동을 전달하는 제스처다.
  @objc private func dragSheetHandle(_ gesture: UIPanGestureRecognizer) {
    /// 손잡이를 누른 뒤 아래 방향으로 이동한 거리(포인트)다.
    let offset = gesture.translation(in: self.view).y
    switch gesture.state {
    case .changed:
      /// 드래그가 시작되기 전 시트 높이다.
      let current = self.sheetHeight(expanded: self.isSheetExpanded)
      self.sheetHeightConstraint.constant = min(
        self.maximumSheetHeight,
        max(min(180, self.maximumSheetHeight), current - offset)
      )
      self.view.layoutIfNeeded()
    case .ended:
      if offset < -Metric.dragThreshold {
        self.setSheetExpanded(true)
      } else if offset > Metric.dragThreshold, !self.isSheetExpanded {
        self.onClose?()
      } else {
        self.setSheetExpanded(offset > Metric.dragThreshold ? false : self.isSheetExpanded)
      }
    case .cancelled, .failed:
      self.setSheetExpanded(self.isSheetExpanded)
    default:
      break
    }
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
    self.setSheetExpanded(true)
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
