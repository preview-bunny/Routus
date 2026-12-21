import UIKit

/// 활동 기록에서 전달받은 한 달의 요약을 전체 화면에 표시한다.
final class MonthlySummaryViewController: UITableViewController {
  /// 첫 활동 찾기를 선택하면 연결 담당자가 추천 화면으로 이동한다.
  var onFindFirstActivity: (() -> Void)?
  /// 기록 변경 후 같은 달의 최신 집계를 제공하는 동작이다.
  var summaryForMonth: ((Date) -> MonthlySummary)?

  /// 현재 표시할 월간 요약과 유형별 항목이다.
  private var viewModel: MonthlySummaryViewModel?

  /// 첫 표시나 기록 변경 시 전달받은 집계로 화면을 갱신한다.
  ///
  /// - Parameter summary: 활동 기록 화면에서 조회한 월간 집계다.
  func configure(with summary: MonthlySummary) {
    self.viewModel = MonthlySummaryViewModel(summary: summary)
    if self.isViewLoaded {
      self.tableView.reloadData()
    }
  }

  /// 다른 화면에서 돌아오면 최초에 선택한 월을 다시 조회한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용하는지 나타낸다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(false, animated: animated)
    guard
      !self.isMovingToParent,
      let month = self.viewModel?.monthStart,
      let summary = self.summaryForMonth?(month),
      summary.monthStart == month
    else {
      return
    }

    self.configure(with: summary)
  }

  /// 완료 기록이 없는 월에만 첫 활동 찾기를 요청한다.
  ///
  /// - Parameter sender: 요약 카드에 있는 첫 활동 찾기 버튼이다.
  @IBAction private func findFirstActivity(_ sender: UIButton) {
    guard self.viewModel?.isEmpty == true else { return }

    self.onFindFirstActivity?()
  }

  // MARK: - UITableViewDataSource

  /// 상단 카드와 집계 항목을 나눠 표시한다.
  ///
  /// - Parameter tableView: 월간 요약 목록이다.
  /// - Returns: 집계를 받기 전에는 0개, 이후에는 카드와 통계 영역의 합이다.
  override func numberOfSections(in tableView: UITableView) -> Int {
    guard
      let model = self.viewModel
    else {
      return 0
    }

    return 1 + model.sections.count
  }

  /// 통계 영역의 제목을 표시한다.
  ///
  /// - Parameters:
  ///   - tableView: 월간 요약 목록이다.
  ///   - section: 제목을 표시할 영역의 순번이다.
  /// - Returns: 상단 카드에는 제목을 생략하고 나머지 영역의 이름을 반환한다.
  override func tableView(
    _ tableView: UITableView,
    titleForHeaderInSection section: Int
  ) -> String? {
    guard
      section > 0
    else {
      return nil
    }

    return self.viewModel?.sections[section - 1].title
  }

  /// 해당 영역에 표시할 항목 수를 구한다.
  ///
  /// - Parameters:
  ///   - tableView: 월간 요약 목록이다.
  ///   - section: 행 수를 구할 영역의 순번이다.
  /// - Returns: 상단 카드 한 개 또는 해당 통계의 항목 수다.
  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    guard
      let model = self.viewModel
    else {
      return 0
    }

    return section == 0 ? 1 : model.sections[section - 1].rows.count
  }

  /// 스토리보드의 상단 카드와 통계 행에 집계를 적용한다.
  ///
  /// - Parameters:
  ///   - tableView: 월간 요약 목록이다.
  ///   - indexPath: 표시할 행의 위치다.
  /// - Returns: 전달받은 집계를 표시하는 셀이다.
  override func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    guard
      let model = self.viewModel
    else {
      preconditionFailure("월간 집계가 필요합니다.")
    }

    if indexPath.section == 0 {
      /// 빈 상태와 월간 완료 횟수를 함께 담당하는 카드다.
      let card = tableView.dequeueReusableCell(withIdentifier: "Overview", for: indexPath)
        as! MonthlyOverviewCell

      card.monthLabel.text = model.monthTitle
      card.headlineLabel.text = model.headline
      card.detailLabel.text = model.detail
      card.findButton.isHidden = !model.isEmpty
      card.findButton.isEnabled = self.onFindFirstActivity != nil
      return card
    }

    /// 이름과 값을 별도 열에 표시하는 통계 행이다.
    let cell = tableView.dequeueReusableCell(withIdentifier: "Metric", for: indexPath)
      as! MonthlyMetricCell

    /// 화면에 표시할 단위를 포함한 항목이다.
    let row = model.sections[indexPath.section - 1].rows[indexPath.row]
    cell.nameLabel.text = row.title
    cell.valueLabel.text = row.value
    cell.accessibilityLabel = "\(row.title), \(row.value)"
    return cell
  }
}

/// 월과 완료 횟수 및 빈 상태를 표시하는 상단 카드다.
final class MonthlyOverviewCell: UITableViewCell {
  /// 서울 기준 연도와 월을 표시한다.
  @IBOutlet weak var monthLabel: UILabel!
  /// 완료 횟수 또는 빈 기록 안내를 표시한다.
  @IBOutlet weak var headlineLabel: UILabel!
  /// 활동 시간 또는 첫 활동 안내를 표시한다.
  @IBOutlet weak var detailLabel: UILabel!
  /// 기록이 없을 때 첫 활동을 찾는다.
  @IBOutlet weak var findButton: UIButton!
}

/// 통계 항목 하나를 표시하는 행이다.
final class MonthlyMetricCell: UITableViewCell {
  /// 통계 항목의 이름이다.
  @IBOutlet weak var nameLabel: UILabel!
  /// 단위를 포함한 값이다.
  @IBOutlet weak var valueLabel: UILabel!
}
