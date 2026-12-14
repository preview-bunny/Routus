import UIKit

/// 전체 화면 장소 검색 (S1-2). 검색어를 정해 메인 지도로 전달한다.
final class PlaceSearchViewController: UIViewController {
  private enum Metric {
    static let rowHeight: CGFloat = 52
    static let visibleRecentCount = 5
  }

  // MARK: Outlets

  @IBOutlet private weak var backButton: UIButton!
  @IBOutlet private weak var searchTextField: UITextField!
  @IBOutlet private weak var scrollView: UIScrollView!
  @IBOutlet private weak var recentTableView: UITableView!
  @IBOutlet private weak var recentTableHeightConstraint: NSLayoutConstraint!
  @IBOutlet private weak var emptyRecentView: UIView!
  @IBOutlet private weak var clearAllButton: UIButton!

  // MARK: Dependencies

  var recentSearchStore: RecentSearchStore!
  var onSubmit: ((String) -> Void)?
  var onBack: (() -> Void)?

  // MARK: State

  private var recentKeywords: [String] = []

  // MARK: Lifecycle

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

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.searchTextField.becomeFirstResponder()
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.view.endEditing(true)
  }

  // MARK: Actions

  @IBAction private func backButtonDidTap(_ sender: UIButton) {
    self.onBack?()
  }

  @IBAction private func clearAllRecentDidTap(_ sender: UIButton) {
    self.recentSearchStore.removeAll()
    self.reloadRecentKeywords()
  }

  @IBAction private func suggestedKeywordDidTap(_ sender: UIButton) {
    guard let keyword = sender.currentTitle else {
      return
    }
    self.submit(keyword)
  }

  // MARK: Private

  private func submit(_ rawKeyword: String) {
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

  private func reloadRecentKeywords() {
    self.recentKeywords = Array(
      self.recentSearchStore.keywords().prefix(Metric.visibleRecentCount)
    )
    let isEmpty = self.recentKeywords.isEmpty
    self.recentTableView.isHidden = isEmpty
    self.emptyRecentView.isHidden = !isEmpty
    self.clearAllButton.isHidden = isEmpty
    self.recentTableHeightConstraint.constant =
      Metric.rowHeight * CGFloat(self.recentKeywords.count)
    self.recentTableView.reloadData()
  }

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

  private func observeKeyboard() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.keyboardWillChangeFrame(_:)),
      name: UIResponder.keyboardWillChangeFrameNotification,
      object: nil
    )
  }

  @objc private func keyboardWillChangeFrame(_ notification: Notification) {
    guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
    else {
      return
    }
    let overlap = max(self.view.bounds.maxY - self.view.convert(frame, from: nil).minY, 0)
    self.scrollView.contentInset.bottom = overlap
    self.scrollView.verticalScrollIndicatorInsets.bottom = overlap
  }
}

// MARK: - UITextFieldDelegate

extension PlaceSearchViewController: UITextFieldDelegate {
  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    self.submit(textField.text ?? "")
    return false
  }
}

// MARK: - UITableViewDataSource

extension PlaceSearchViewController: UITableViewDataSource {
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    return self.recentKeywords.count
  }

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

extension PlaceSearchViewController: UITableViewDelegate {
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.submit(self.recentKeywords[indexPath.row])
  }
}

// MARK: - 뷰 탐색 도우미

private extension UIView {
  func allSubviews<T: UIView>(ofType type: T.Type) -> [T] {
    return self.subviews.flatMap { subview -> [T] in
      let matches = (subview as? T).map { [$0] } ?? []
      return matches + subview.allSubviews(ofType: type)
    }
  }
}
