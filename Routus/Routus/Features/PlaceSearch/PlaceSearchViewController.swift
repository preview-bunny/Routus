import UIKit

/// 전체 화면 장소 검색 (S1-2). 검색어를 정해 메인 지도로 전달한다.
final class PlaceSearchViewController: UIViewController {
  /// 화면 배치와 애니메이션에 쓰는 수치 상수를 모아 둔다.
  private enum Metric {
    /// 최근 검색어 한 행의 높이.
    static let rowHeight: CGFloat = 52
    /// 화면에 보여주는 최근 검색어의 최대 개수.
    static let visibleRecentCount = 5
  }

  // MARK: Outlets

  /// 최근 검색어를 모두 지우는 버튼.
  /// 최근 검색어가 없을 때 보여주는 안내.
  /// 최근 검색어 목록의 높이 제약.
  /// 최근 검색어 목록.
  /// 키보드에 맞춰 스크롤 영역을 조정하는 스크롤 뷰.
  /// 검색어를 입력하는 필드.
  /// 이전 화면으로 돌아가는 버튼.
  @IBOutlet private weak var backButton: UIButton!
  @IBOutlet private weak var searchTextField: UITextField!
  @IBOutlet private weak var scrollView: UIScrollView!
  @IBOutlet private weak var recentTableView: UITableView!
  @IBOutlet private weak var recentTableHeightConstraint: NSLayoutConstraint!
  @IBOutlet private weak var emptyRecentView: UIView!
  @IBOutlet private weak var clearAllButton: UIButton!

  // MARK: Dependencies

  /// 최근 검색어 저장소. Coordinator가 전달한다.
  var recentSearchStore: RecentSearchStore!
  /// 검색어를 확정했을 때 호출하는 동작.
  var onSubmit: ((String) -> Void)?
  /// 뒤로 가기를 눌렀을 때 호출하는 동작.
  var onBack: (() -> Void)?

  // MARK: State

  /// 화면에 보여주는 최근 검색어.
  private var recentKeywords: [String] = []

  // MARK: Lifecycle

  /// 화면이 메모리에 로드된 뒤 초기 설정을 한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.backButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
    self.backButton.tintColor = .label

    self.searchTextField.delegate = self
    self.searchTextField.returnKeyType = .search

    self.recentTableView.dataSource = self
    self.recentTableView.delegate = self
    self.recentTableView.rowHeight = Metric.rowHeight
    self.recentTableView.isScrollEnabled = false
    self.recentTableView.backgroundColor = .clear

    self.configureSuggestedChips()
    self.reloadRecentKeywords()
    self.observeKeyboard()
  }

  /// 화면이 나타나기 직전에 내비게이션 바 상태를 맞춘다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

  /// 화면이 나타난 직후에 필요한 동작을 시작한다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.searchTextField.becomeFirstResponder()
  }

  /// 화면이 사라지기 직전에 진행 중인 동작을 정리한다.
  ///
  /// - Parameter animated: 애니메이션을 적용할지 여부.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.view.endEditing(true)
  }

  // MARK: Actions

  /// 이전 화면으로 돌아간다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func backButtonDidTap(_ sender: UIButton) {
    self.onBack?()
  }

  /// 최근 검색어를 모두 지운다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func clearAllRecentDidTap(_ sender: UIButton) {
    self.recentSearchStore.removeAll()
    self.reloadRecentKeywords()
  }

  /// 누른 추천 키워드로 검색한다.
  ///
  /// - Parameter sender: 동작을 일으킨 버튼.
  @IBAction private func suggestedKeywordDidTap(_ sender: UIButton) {
    guard let keyword = sender.currentTitle else {
      return
    }
    self.submit(keyword)
  }

  // MARK: Private

  /// 검색어를 검증해 최근 검색어에 저장하고 검색을 확정한다.
  ///
  /// - Parameter rawKeyword: 입력한 검색어 원문.
  private func submit(_ rawKeyword: String) {
    /// 앞뒤 공백을 제거한 검색어.
    let keyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
    // 빈 검색어는 검색하지 않고 입력 상태를 유지한다.
    guard !keyword.isEmpty else {
      self.searchTextField.text = ""
      self.searchTextField.becomeFirstResponder()
      return
    }
    self.recentSearchStore.add(keyword)
    self.view.endEditing(true)
    self.onSubmit?(keyword)
  }

  /// 최근 검색어를 다시 읽어 목록과 안내를 갱신한다.
  private func reloadRecentKeywords() {
    self.recentKeywords = Array(
      self.recentSearchStore.keywords().prefix(Metric.visibleRecentCount)
    )
    /// 표시할 최근 검색어가 없는지 여부.
    let isEmpty = self.recentKeywords.isEmpty
    self.recentTableView.isHidden = isEmpty
    self.emptyRecentView.isHidden = !isEmpty
    self.clearAllButton.isHidden = isEmpty
    self.recentTableHeightConstraint.constant =
      Metric.rowHeight * CGFloat(self.recentKeywords.count)
    self.recentTableView.reloadData()
  }

  /// 추천 키워드 버튼의 글자가 길면 줄어들도록 설정한다.
  private func configureSuggestedChips() {
    for button in self.view.allSubviews(ofType: UIButton.self) where button.tag == 0 {
      guard button.superview is UIStackView else {
        continue
      }
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.titleLabel?.minimumScaleFactor = 0.7
    }
  }

  // MARK: Keyboard

  /// 키보드 크기 변화를 구독한다.
  private func observeKeyboard() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.keyboardWillChangeFrame(_:)),
      name: UIResponder.keyboardWillChangeFrameNotification,
      object: nil
    )
  }

  /// 키보드가 가리는 만큼 스크롤 영역의 아래 여백을 늘린다.
  ///
  /// - Parameter notification: 키보드 프레임 변경 알림.
  @objc private func keyboardWillChangeFrame(_ notification: Notification) {
    guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
    else {
      return
    }
    /// 키보드가 화면을 가리는 높이.
    let overlap = max(self.view.bounds.maxY - self.view.convert(frame, from: nil).minY, 0)
    self.scrollView.contentInset.bottom = overlap
    self.scrollView.verticalScrollIndicatorInsets.bottom = overlap
  }
}

// MARK: - UITextFieldDelegate

/// 검색어 입력 필드의 검색 키 입력을 처리한다.
extension PlaceSearchViewController: UITextFieldDelegate {
  /// 검색 키를 누르면 입력한 검색어로 검색한다.
  ///
  /// - Parameter textField: 이벤트가 발생한 입력 필드.
  /// - Returns: 기본 입력 처리를 하지 않으려면 false.
  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    self.submit(textField.text ?? "")
    return false
  }
}

// MARK: - UITableViewDataSource

/// 최근 검색어 목록에 행을 공급한다.
extension PlaceSearchViewController: UITableViewDataSource {
  /// 최근 검색어 행 수를 돌려준다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - section: 행 수를 구할 섹션 번호.
  /// - Returns: 표시할 최근 검색어 수.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.recentKeywords.count
  }

  /// 최근 검색어 행에 검색어를 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  /// - Returns: 최근 검색어를 표시한 행.
  func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard let cell = tableView.dequeueReusableCell(
      withIdentifier: RecentSearchCell.reuseIdentifier,
      for: indexPath
    ) as? RecentSearchCell else {
      return UITableViewCell()
    }
    cell.configure(with: self.recentKeywords[indexPath.row])
    return cell
  }
}

// MARK: - UITableViewDelegate

/// 최근 검색어 선택을 처리한다.
extension PlaceSearchViewController: UITableViewDelegate {
  /// 선택한 최근 검색어로 다시 검색한다.
  ///
  /// - Parameters:
  ///   - tableView: 이벤트가 발생한 테이블 뷰.
  ///   - indexPath: 대상 행의 위치.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.submit(self.recentKeywords[indexPath.row])
  }
}

// MARK: - 뷰 탐색 도우미

/// 뷰 계층에서 특정 타입의 하위 뷰를 찾는다.
private extension UIView {
  /// 모든 하위 뷰에서 지정한 타입의 뷰를 찾아 돌려준다.
  ///
  /// - Parameter type: 찾을 뷰의 타입.
  /// - Returns: 지정한 타입에 해당하는 하위 뷰 목록.
  func allSubviews<T: UIView>(ofType type: T.Type) -> [T] {
    return self.subviews.flatMap { subview -> [T] in
      /// 현재 하위 뷰 중 지정한 타입에 해당하는 뷰.
      let matches = (subview as? T).map { [$0] } ?? []
      return matches + subview.allSubviews(ofType: type)
    }
  }
}
