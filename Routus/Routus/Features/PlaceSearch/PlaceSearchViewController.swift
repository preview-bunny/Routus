import UIKit

/// 장소 검색 입력과 최근 검색어 목록을 표시하고 제출을 전달한다.
final class PlaceSearchViewController: UIViewController {
  /// 최근 검색어와 추천 키워드를 함께 스크롤하는 영역이다.
  @IBOutlet private weak var scrollView: UIScrollView!
  /// 키보드의 위치를 따르는 제약으로 교체할 스크롤 영역의 초기 하단 제약이다.
  @IBOutlet private weak var scrollBottomConstraint: NSLayoutConstraint!
  /// 사용자가 장소 검색어를 입력하는 텍스트 필드다.
  @IBOutlet private weak var searchField: UITextField!
  /// 최근 검색어를 한 줄씩 표시하는 목록이다.
  @IBOutlet private weak var recentSearchesTable: UITableView!
  /// 최근 검색어 행의 개수에 맞춰 조정하는 목록 높이 제약이다.
  @IBOutlet private weak var recentSearchesHeight: NSLayoutConstraint!
  /// 최근 검색어가 없을 때 표시하는 안내 문구다.
  @IBOutlet private weak var emptyHistoryLabel: UILabel!
  /// 최근 검색어를 한 번에 지우는 버튼이다.
  @IBOutlet private weak var clearHistoryButton: UIButton!
  /// 누르면 검색어로 제출되는 추천 키워드 버튼 모음이다.
  @IBOutlet private var keywordButtons: [UIButton]!

  /// 최근 검색어 저장과 삭제를 처리하는 화면 모델이다.
  private var viewModel = PlaceSearchViewModel()
  /// 검색 화면을 열 때 입력칸에 미리 채울 검색어다.
  private var initialKeyword: String?
  /// 제출한 검색어 또는 취소를 나타내는 `nil`을 코디네이터에 한 번 전달한다.
  private var onFinish: ((String?) -> Void)?
  /// 첫 화면 표시에서 검색 입력칸에 포커스를 줬는지 기록한다.
  private var didFocusSearchField = false
  /// 검색 화면을 열기 전 네비게이션 바가 숨겨져 있었는지 기록한다.
  private var previousNavigationBarHidden: Bool?

  /// 화면을 표시하기 전에 초기 검색어와 제출·취소 후 동작을 설정한다.
  ///
  /// - Parameters:
  ///   - initialKeyword: 입력칸에 미리 표시할 검색어다. 값이 없으면 빈 입력칸으로 시작한다.
  ///   - onFinish: 앞뒤 공백을 제거한 검색어를 받는다. 사용자가 취소하면 `nil`을 받는다.
  func configure(initialKeyword: String?, onFinish: @escaping (String?) -> Void) {
    self.initialKeyword = initialKeyword
    self.onFinish = onFinish
  }

  /// 초기 검색어, 목록, 키보드에 따른 스크롤 영역을 설정한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.searchField.text = self.initialKeyword
    self.searchField.delegate = self
    self.searchField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 18, height: 1))
    self.searchField.leftViewMode = .always
    self.addSubtleShadow(to: self.searchField)
    self.recentSearchesTable.dataSource = self
    self.recentSearchesTable.delegate = self
    /// 그림자와 글자 크기를 설정할 각 추천 키워드 버튼이다.
    for button in self.keywordButtons {
      self.addSubtleShadow(to: button)
      button.titleLabel?.adjustsFontSizeToFitWidth = true
    }

    self.scrollBottomConstraint.isActive = false
    self.scrollView.bottomAnchor.constraint(equalTo: self.view.keyboardLayoutGuide.topAnchor)
      .isActive = true
    self.renderHistory()
  }

  /// 이전 네비게이션 바의 표시 상태를 기억하고 화면 자체의 검색 헤더를 사용한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용하는지 나타낸다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    /// 검색 화면을 표시하는 네비게이션 컨트롤러다.
    guard let navigationController = self.navigationController else { return }

    if self.previousNavigationBarHidden == nil {
      self.previousNavigationBarHidden = navigationController.isNavigationBarHidden
    }
    navigationController.setNavigationBarHidden(true, animated: animated)
  }

  /// 검색 화면이 처음 표시되면 입력칸을 선택해 키보드를 연다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용했는지 나타낸다.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !self.didFocusSearchField else { return }

    self.didFocusSearchField = true
    self.searchField.becomeFirstResponder()
  }

  /// 검색 화면을 닫을 때 진입 전 네비게이션 바의 표시 상태를 복원한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용하는지 나타낸다.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    /// 진입 전에 보관한 네비게이션 바의 표시 상태다.
    guard self.isMovingFromParent, let previousNavigationBarHidden else { return }

    self.navigationController?.setNavigationBarHidden(
      previousNavigationBarHidden,
      animated: animated
    )
  }

  /// 검색어를 제출하지 않고 이전 화면으로 돌아간다.
  ///
  /// - Parameter sender: 화면 상단의 뒤로가기 버튼이다.
  @IBAction private func goBack(_ sender: UIButton) {
    self.finish(with: nil)
  }

  /// 최근 검색 기록을 모두 지우고 목록을 갱신한다.
  ///
  /// - Parameter sender: 최근 검색어의 모두 삭제 버튼이다.
  @IBAction private func clearHistory(_ sender: UIButton) {
    self.viewModel.clearHistory()
    self.renderHistory()
  }

  /// 추천 키워드 버튼에 표시된 검색어를 제출한다.
  ///
  /// - Parameter sender: 사용자가 선택한 추천 키워드 버튼이다.
  @IBAction private func selectKeyword(_ sender: UIButton) {
    /// 버튼 제목으로 표시된 추천 검색어다.
    if let keyword = sender.title(for: .normal) {
      self.submit(keyword)
    }
  }

  /// 유효한 검색어를 기록에 저장하고 제출 콜백을 한 번 호출한다.
  ///
  /// - Parameter input: 사용자가 입력하거나 목록에서 선택한 검색어다.
  private func submit(_ input: String) {
    guard self.onFinish != nil else { return }
    /// 앞뒤 공백을 제거한 유효한 검색어다.
    guard let keyword = self.viewModel.submit(input) else { return }

    self.finish(with: keyword)
  }

  /// 키보드를 닫고 화면 종료 결과를 한 번만 전달한다.
  ///
  /// - Parameter keyword: 제출한 검색어다. 취소로 종료할 때는 `nil`이다.
  private func finish(with keyword: String?) {
    /// 화면을 열기 전에 설정한 제출·취소 처리 동작이다.
    guard let onFinish = self.onFinish else { return }

    self.onFinish = nil
    self.searchField.resignFirstResponder()
    onFinish(keyword)
  }

  /// 최근 검색어 개수에 맞춰 목록의 높이와 빈 상태 표시를 갱신한다.
  private func renderHistory() {
    /// 현재 표시할 최근 검색어 행의 개수다.
    let count = self.viewModel.recentKeywords.count
    self.recentSearchesHeight.constant = CGFloat(count) * self.recentSearchesTable.rowHeight
    self.recentSearchesTable.isHidden = count == 0
    self.emptyHistoryLabel.isHidden = count > 0
    self.clearHistoryButton.isEnabled = count > 0
    self.recentSearchesTable.reloadData()
  }

  /// 검색창이나 추천 키워드 버튼 아래에 옅은 그림자를 표시한다.
  ///
  /// - Parameter view: 그림자를 적용할 화면 요소다.
  private func addSubtleShadow(to view: UIView) {
    view.clipsToBounds = false
    view.layer.shadowColor = UIColor.black.cgColor
    view.layer.shadowOpacity = 0.12
    view.layer.shadowOffset = CGSize(width: 0, height: 1)
    view.layer.shadowRadius = 2
  }
}

/// 검색 키를 눌렀을 때의 동작을 처리한다.
extension PlaceSearchViewController: UITextFieldDelegate {
  /// 검색 키를 누르면 현재 입력값을 제출한다.
  ///
  /// - Parameter textField: 검색 키 이벤트를 보낸 입력칸이다.
  /// - Returns: 화면에서 키 입력을 직접 처리하므로 항상 `false`를 반환한다.
  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    self.submit(textField.text ?? "")
    return false
  }
}

/// 최근 검색어 행의 표시, 선택과 개별 삭제를 처리한다.
extension PlaceSearchViewController: UITableViewDataSource, UITableViewDelegate {
  /// 최근 검색 목록에 필요한 행 수를 반환한다.
  ///
  /// - Parameters:
  ///   - tableView: 행 개수를 요청한 최근 검색어 목록이다.
  ///   - section: 행 수를 계산할 섹션의 위치다.
  /// - Returns: 저장된 최근 검색어 개수다.
  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    self.viewModel.recentKeywords.count
  }

  /// 해당 검색어와 시계 아이콘을 표시하는 행을 구성한다.
  ///
  /// - Parameters:
  ///   - tableView: 행을 표시할 최근 검색어 목록이다.
  ///   - indexPath: 표시할 검색어의 섹션과 행 위치다.
  /// - Returns: 검색어와 아이콘 표시를 설정한 행이다.
  func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    /// 스토리보드에 등록된 재사용 가능한 최근 검색어 행이다.
    let cell = tableView.dequeueReusableCell(withIdentifier: "RecentSearchCell", for: indexPath)
    /// 행에 표시할 문구, 시계 아이콘과 여백을 담는 설정이다.
    var content = cell.defaultContentConfiguration()

    content.text = self.viewModel.recentKeywords[indexPath.row]
    content.image = UIImage(
      systemName: "clock",
      withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)
    )
    content.imageProperties.tintColor = .secondaryLabel
    content.imageToTextPadding = 12
    content.directionalLayoutMargins = NSDirectionalEdgeInsets(
      top: 0,
      leading: 14,
      bottom: 0,
      trailing: 14
    )
    content.textProperties.font = .preferredFont(forTextStyle: .headline)
    cell.contentConfiguration = content

    return cell
  }

  /// 사용자가 선택한 최근 검색어를 다시 제출한다.
  ///
  /// - Parameters:
  ///   - tableView: 검색어를 선택한 최근 검색어 목록이다.
  ///   - indexPath: 사용자가 선택한 검색어의 섹션과 행 위치다.
  func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    self.submit(self.viewModel.recentKeywords[indexPath.row])
  }

  /// 최근 검색어 행을 밀었을 때 표시할 삭제 동작을 만든다.
  ///
  /// - Parameters:
  ///   - tableView: 스와이프한 행이 속한 최근 검색어 목록이다.
  ///   - indexPath: 삭제 버튼을 표시할 검색어의 섹션과 행 위치다.
  /// - Returns: 버튼을 눌러야 삭제되는 스와이프 동작 설정이다.
  func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    /// 스와이프를 시작한 행의 검색어다.
    let keyword = self.viewModel.recentKeywords[indexPath.row]
    /// 버튼을 누르면 검색어를 지우고 목록을 갱신하는 동작이다.
    let delete = UIContextualAction(style: .destructive, title: "삭제") {
      [weak self] _, _, done in
      /// 아직 표시 중이며 선택한 검색어를 삭제할 수 있는 검색 화면이다.
      guard let self, self.viewModel.removeKeyword(keyword) else {
        done(false)
        return
      }

      done(true)
      self.renderHistory()
    }
    /// 끝까지 밀어도 버튼을 눌러야 삭제되도록 설정하는 스와이프 동작 묶음이다.
    let configuration = UISwipeActionsConfiguration(actions: [delete])
    configuration.performsFirstActionWithFullSwipe = false

    return configuration
  }
}
