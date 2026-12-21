import UIKit

/// 이달 집계와 방문별 완료 내역을 표시하는 공통 행이다.
final class ActivityHistoryCell: UITableViewCell {
  /// 완료 횟수 또는 활동명이다.
  @IBOutlet weak var titleLabel: UILabel!
  /// 평균 시간 또는 장소와 완료 시각이다.
  @IBOutlet weak var subtitleLabel: UILabel!
  /// 지출과 현장 시간 내역이다.
  @IBOutlet weak var detailLabel: UILabel!
  /// 활동 유형별 횟수 또는 현재 평가다.
  @IBOutlet weak var ratingLabel: UILabel!
}

/// 마이페이지와 기록 목록에서 같은 실행 저장소를 사용하게 한다.
final class ActivityHistoryCoordinator {
  /// 활동 기록에서 선택한 월간 집계를 스토리보드 전환에 전달한다.
  ///
  /// - Parameters:
  ///   - screen: 내 활동 기록 화면이다.
  ///   - store: 마이페이지의 활동 저장소다.
  ///   - onFindFirstActivity: 완료 기록이 없는 달에 추천 조건을 여는 동작이다.
  func prepare(
    _ screen: ActivityHistoryViewController,
    store: FileActivityStore,
    onFindFirstActivity: (() -> Void)?
  ) {
    screen.viewModel = ActivityHistoryViewModel(store: store, date: Date())
    screen.onFindFirstActivity = onFindFirstActivity
    screen.onShowMonth = { [weak screen] summary, _ in
      screen?.performSegue(withIdentifier: "showMonth", sender: summary)
    }
    screen.hidesBottomBarWhenPushed = true
  }

  /// 처음 전달한 월과 같은 달의 기록을 화면 복귀 시 다시 집계한다.
  ///
  /// - Parameters:
  ///   - screen: 스토리보드에서 연결한 월간 요약 화면이다.
  ///   - summary: 기록 목록에서 선택한 월의 집계다.
  ///   - store: 기록 목록과 공유하는 저장소다.
  ///   - onFindFirstActivity: 빈 화면에서 추천 조건을 여는 동작이다.
  static func prepareMonth(
    _ screen: MonthlySummaryViewController,
    summary: MonthlySummary,
    store: FileActivityStore,
    onFindFirstActivity: (() -> Void)?
  ) {
    screen.summaryForMonth = { store.monthlySummary(containing: $0) }
    screen.onFindFirstActivity = onFindFirstActivity
    screen.configure(with: summary)
  }
}

/// 이번 달 요약과 최신순 완료 기록을 표시한다.
final class ActivityHistoryViewController: UITableViewController {
  /// 전체 기록이 비었을 때 월간 요약 아래에 표시할 탐험가 영역이다.
  @IBOutlet private var emptyHistoryFooter: UIView!

  /// 기록을 다시 조회하고 평가를 수정하는 상태다.
  var viewModel: ActivityHistoryViewModel?
  /// 월간 요약을 담당 화면에 전달한다.
  var onShowMonth: ((MonthlySummary, Date) -> Void)?
  /// 월간 요약의 빈 화면에서 실행할 추천 진입 동작이다.
  var onFindFirstActivity: (() -> Void)?
  /// 화면에 표시 중인 실행 목록이다.
  private var records = [ActivityRecord]()
  /// 월간 통계와 같은 서울 시각으로 완료 시점을 표시한다.
  private let clock = DateFormatter()

  /// 월간 화면에 선택한 집계와 같은 저장소를 연결한다.
  ///
  /// - Parameters:
  ///   - segue: 활동 기록에서 월간 요약으로 이동하는 전환이다.
  ///   - sender: 선택한 월의 집계다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard
      segue.identifier == "showMonth",
      let month = segue.destination as? MonthlySummaryViewController,
      let summary = sender as? MonthlySummary,
      let store = self.viewModel?.store
    else {
      return
    }

    ActivityHistoryCoordinator.prepareMonth(
      month,
      summary: summary,
      store: store,
      onFindFirstActivity: self.onFindFirstActivity
    )
  }

  /// 날짜 표시 방식을 설정한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.clock.locale = Locale(identifier: "ko_KR")
    self.clock.timeZone = TimeZone(identifier: "Asia/Seoul")
    self.clock.dateFormat = "yyyy.MM.dd HH:mm"
  }

  /// 화면 복귀 시 기록 변경과 삭제 결과를 반영한다.
  ///
  /// - Parameter animated: 화면 전환 애니메이션 적용 여부다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(false, animated: animated)
    self.refresh()
  }

  /// 전체 기록을 최신순으로 표시하고 기록이 없으면 탐험가를 보여 준다.
  private func refresh() {
    self.records = self.viewModel?.store.records() ?? []
    self.tableView.tableFooterView = self.records.isEmpty ? self.emptyHistoryFooter : nil
    self.tableView.reloadData()
  }

  /// 월간 요약과 전체 기록을 나누고 빈 안내는 한 번만 표시한다.
  ///
  /// - Parameter tableView: 활동 기록 표다.
  /// - Returns: 표시할 영역의 수다.
  override func numberOfSections(in tableView: UITableView) -> Int {
    self.records.isEmpty ? 1 : 2
  }

  /// 첫 영역은 월간 집계 한 건으로 구성한다.
  ///
  /// - Parameters:
  ///   - tableView: 활동 기록 표다.
  ///   - section: 표시할 영역 번호다.
  /// - Returns: 요약 한 건 또는 전체 기록 수다.
  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    section == 0 ? 1 : self.records.count
  }

  /// 요약 대상과 전체 목록을 구분한다.
  ///
  /// - Parameters:
  ///   - tableView: 활동 기록 표다.
  ///   - section: 제목을 표시할 영역이다.
  /// - Returns: 월간 요약 또는 전체 기록 제목이다.
  override func tableView(
    _ tableView: UITableView,
    titleForHeaderInSection section: Int
  ) -> String? {
    section == 0 ? "이번 달" : "전체 기록 · 최신순"
  }

  /// 집계와 개별 실행을 구분하고 재사용된 행의 상태를 갱신한다.
  ///
  /// - Parameters:
  ///   - tableView: 활동 기록 표다.
  ///   - indexPath: 표시할 영역과 행 번호다.
  /// - Returns: 월간 요약 또는 활동 기록 행이다.
  override func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    /// 스토리보드에서 만든 가변 높이 행이다.
    let cell = tableView.dequeueReusableCell(withIdentifier: "Record", for: indexPath)
      as! ActivityHistoryCell

    guard let model = self.viewModel else { return cell }

    if indexPath.section == 0 {
      /// 완료한 현장 활동만 집계한 결과다.
      let month = model.summary
      /// 이달에 기록이 없으면 전체 이력 여부에 맞춰 안내한다.
      let empty = month.completedCount == 0
      cell.backgroundColor = UIColor(named: "CardLightGreen")
      cell.titleLabel.text = empty ? "이번 달 완료한 활동이 없어요"
        : "\(month.completedCount)회 완료 · 총 \(month.totalMinutes)분"
      cell.subtitleLabel.text = empty ? "활동을 마치고 직접 완료하면 여기에 기록돼요."
        : "평균 \(month.averageMinutes)분 · 처음 방문한 곳 \(month.firstVisitCount)곳"
      cell.detailLabel.text = empty ? nil : model.spending
      cell.ratingLabel.text = empty ? nil : model.activities
      cell.selectionStyle = self.onShowMonth == nil ? .none : .default
      cell.accessoryType = self.onShowMonth == nil ? .none : .disclosureIndicator
    } else {
      /// 같은 장소를 여러 번 방문해도 실행 단위로 보여준다.
      let row = self.records[indexPath.row]
      /// 사용자가 선택한 평가다.
      let rating = row.completion.rating == .good ? "좋았어요" : "보통"
      cell.backgroundColor = UIColor(named: "RoutusCard")
      cell.titleLabel.text = row.activityName
      cell.subtitleLabel.text = row.placeName + " · "
        + self.clock.string(from: row.completion.completedAt)
      cell.detailLabel.text = model.detail(for: row.completion)
      cell.ratingLabel.text = "\(rating) · 평가 수정"
      cell.selectionStyle = .default
      cell.accessoryType = .none
    }
    cell.detailLabel.isHidden = cell.detailLabel.text == nil
    cell.ratingLabel.isHidden = cell.ratingLabel.text == nil
    return cell
  }

  /// 월간 요약과 이미 사라진 행에는 삭제 동작을 제공하지 않는다.
  ///
  /// - Parameters:
  ///   - tableView: 활동 기록 표다.
  ///   - indexPath: 삭제 가능 여부를 확인할 행이다.
  /// - Returns: 개별 완료 기록이면 참이다.
  override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
    indexPath.section == 1 && self.records.indices.contains(indexPath.row)
  }

  /// 왼쪽으로 밀면 삭제 버튼을 표시하고 끝까지 밀어도 자동 실행하지 않는다.
  ///
  /// - Parameters:
  ///   - tableView: 활동 기록 표다.
  ///   - indexPath: 사용자가 밀고 있는 행이다.
  /// - Returns: 기록 한 건의 삭제 버튼 구성이다.
  override func tableView(
    _ tableView: UITableView,
    trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
  ) -> UISwipeActionsConfiguration? {
    guard self.tableView(tableView, canEditRowAt: indexPath) else { return nil }

    /// 확인 전에 행 순서가 바뀌어도 선택한 방문을 유지한다.
    let item = self.records[indexPath.row]

    /// 먼저 스와이프를 닫고 실제 삭제는 확인 후 처리한다.
    let action = UIContextualAction(style: .destructive, title: "삭제") { [weak self] _, _, done in
      done(false)
      self?.confirmDeletion(of: item)
    }

    action.image = UIImage(systemName: "trash")
    /// 실수로 길게 미는 경우를 보호한다.
    let configuration = UISwipeActionsConfiguration(actions: [action])
    configuration.performsFirstActionWithFullSwipe = false
    return configuration
  }

  /// 기록을 길게 누르면 스와이프와 같은 삭제 확인 절차를 제공한다.
  ///
  /// - Parameters:
  ///   - tableView: 활동 기록 표다.
  ///   - indexPath: 길게 누른 기록의 위치다.
  ///   - point: 행 안에서 메뉴를 요청한 지점이다.
  /// - Returns: 개별 기록에만 표시할 메뉴 구성이다.
  override func tableView(
    _ tableView: UITableView,
    contextMenuConfigurationForRowAt indexPath: IndexPath,
    point: CGPoint
  ) -> UIContextMenuConfiguration? {
    guard self.tableView(tableView, canEditRowAt: indexPath) else { return nil }

    /// 메뉴가 열린 시점의 방문이다.
    let item = self.records[indexPath.row]
    return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
      /// 선택한 기록만 삭제하는 메뉴 항목이다.
      let action = UIAction(
        title: "삭제",
        image: UIImage(systemName: "trash"),
        attributes: .destructive
      ) { [weak self] _ in
        self?.confirmDeletion(of: item)
      }

      return UIMenu(children: [action])
    }
  }

  /// 같은 장소의 방문을 구분할 수 있도록 완료 시각과 활동명을 보여준다.
  ///
  /// - Parameter item: 사용자가 선택한 완료 기록이다.
  private func confirmDeletion(of item: ActivityRecord) {
    /// 되돌릴 수 없는 작업임을 안내한다.
    let alert = UIAlertController(
      title: "이 활동 기록을 삭제할까요?",
      message: "\(item.activityName) · \(item.placeName)\n"
        + self.clock.string(from: item.completion.completedAt)
        + "\n삭제한 기록은 복구할 수 없어요.",
      preferredStyle: .alert
    )

    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    alert.addAction(UIAlertAction(title: "삭제", style: .destructive) { [weak self] _ in
      self?.deleteRecord(executionID: item.completion.executionID)
    })
    self.present(alert, animated: true)
  }

  /// 삭제 결과를 저장소에서 다시 읽어 월간 요약과 목록을 함께 갱신한다.
  ///
  /// - Parameter executionID: 삭제를 확인한 방문의 실행 식별자다.
  func deleteRecord(executionID: UUID) {
    guard let model = self.viewModel else { return }

    do {
      try model.store.deleteRecord(executionID: executionID)
      ResultBanner(
        message: "활동 기록을 삭제했어요",
        symbol: "trash",
        tint: .secondaryLabel
      )
        .show(in: self.view)
    } catch {
      self.showRoutusMessage("기록을 삭제하지 못했어요. 다시 시도해 주세요.")
    }

    self.refresh()
  }

  /// 완료 기록을 새로 만들지 않고 해당 실행의 평가만 변경한다.
  ///
  /// - Parameters:
  ///   - tableView: 활동 기록 표다.
  ///   - indexPath: 선택한 영역과 행 번호다.
  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard let model = self.viewModel else { return }

    if indexPath.section == 0 {
      self.onShowMonth?(model.summary, model.summary.monthStart)
      return
    }
    /// 대화상자를 연 뒤 목록이 바뀌어도 같은 실행만 수정한다.
    let item = self.records[indexPath.row]

    /// 기존 평가에서 다른 평가로 변경할지 묻는다.
    let alert = UIAlertController(
      title: item.activityName,
      message: item.placeName + " · " + self.clock.string(from: item.completion.completedAt),
      preferredStyle: .alert
    )

    /// 현재 평가에서 변경할 수 있는 다른 선택지다.
    let next: ActivityCompletion.Rating = item.completion.rating == .good ? .normal : .good
    /// 변경 후의 값을 명시한다.
    let title = next == .good ? "좋았어요로 변경" : "보통으로 변경"
    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
      do {
        try model.store.updateRating(next, executionID: item.completion.executionID)
        if let view = self?.viewIfLoaded {
          ResultBanner(
            message: "평가를 변경했어요",
            symbol: "checkmark.circle.fill",
            tint: .routusAccent
          )
            .show(in: view)
        }
      } catch {
        self?.showRoutusMessage("평가를 변경하지 못했어요. 다시 시도해 주세요.")
      }

      self?.refresh()
    })
    self.present(alert, animated: true)
  }
}
