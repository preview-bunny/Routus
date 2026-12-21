import UIKit

/// 추천 조건 입력과 제출을 처리한다.
final class QuickSearchConditionsViewController: UIViewController {
  /// 남은 시간을 선택하는 컨트롤이다.
  @IBOutlet private weak var timeControl: RoutusSegmentedControl!
  /// 예산 범위를 선택하는 컨트롤이다.
  @IBOutlet private weak var budgetControl: RoutusSegmentedControl!
  /// 남은 시간을 분 단위로 입력한다.
  @IBOutlet private weak var timeEdit: UIButton!
  /// 비용 상한을 원 단위로 입력한다.
  @IBOutlet private weak var budgetEdit: UIButton!
  /// 무료 고정 시 숨기는 예산 변경 버튼 묶음이다.
  @IBOutlet private weak var budgetActions: UIStackView!
  /// 예산 상한을 해제하는 버튼이다.
  @IBOutlet private weak var unlimitedButton: UIButton!
  /// 실내 선호를 지원하지 않을 때 제목과 스위치를 함께 숨긴다.
  @IBOutlet private weak var indoorRow: UIStackView!
  /// 실내 활동을 우선할지 설정한다.
  @IBOutlet private weak var indoorSwitch: UISwitch!
  /// 활동을 여러 개 선택할 수 있는 버튼들이다.
  @IBOutlet private var activityButtons: [UIButton]!
  /// 현재 조건으로 추천을 요청하는 버튼이다.
  @IBOutlet private weak var submitButton: UIButton!

  /// 현재 입력 중인 조건과 제출 여부를 관리한다.
  var viewModel = QuickSearchConditionsViewModel()
  /// 제출한 조건을 검색 흐름에 전달한다.
  var onSubmit: ((RecommendationCriteria) -> Void)?

  /// 입력 컨트롤을 구성하고 기존 조건을 표시한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    /// 선택 상태에 따라 글자색을 지정할 시간과 예산 컨트롤이다.
    for control in [self.timeControl, self.budgetControl].compactMap({ $0 }) {
      control.setTitleColor(.routusText, for: .normal)
      control.setTitleColor(.white, for: .selected)
    }
    for button in self.activityButtons {
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.titleLabel?.minimumScaleFactor = 0.75
    }
    /// 추천 제출 버튼의 글래스 스타일 설정이다.
    var submit = UIButton.Configuration.prominentGlass()
    submit.title = "이 조건으로 추천받기"
    submit.baseBackgroundColor = .routusAccent
    self.submitButton.configuration = submit
    if !self.viewModel.supportsMinutePreferences {
      // 뒤에서부터 제거해 스토리보드의 원래 항목 번호를 유지한다.
      for (index, minutes) in QuickSearchConditionsViewModel.minutes.enumerated().reversed() {
        if !self.viewModel.visibleMinutes.contains(minutes) {
          self.timeControl.removeSegment(at: index, animated: false)
        }
      }
      self.timeControl.setTitle("2시간+", forSegmentAt: self.timeControl.numberOfSegments - 1)
      self.timeEdit.isHidden = true
      self.indoorRow.isHidden = true
    }
    self.updateSelections()
  }

  /// 이전 지도 화면으로 취소할 수 있게 시스템 내비게이션 바를 표시한다.
  ///
  /// - Parameter animated: 전환에 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(false, animated: animated)
  }

  /// 선택한 시간 구간을 조건에 반영한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func timeDidChange(_ sender: UISegmentedControl) {
    /// 선택한 항목의 남은 시간이다.
    let minutes = self.viewModel.visibleMinutes[sender.selectedSegmentIndex]
    self.viewModel.apply(String(minutes), isTime: true)
    self.updateSelections()
  }

  /// 선택한 예산 구간을 조건에 반영한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func budgetDidChange(_ sender: UISegmentedControl) {
    /// 선택한 항목의 비용 상한이다.
    let budget = QuickSearchConditionsViewModel.budgets[sender.selectedSegmentIndex]
    self.viewModel.apply(String(budget), isTime: false)
    self.updateSelections()
  }

  /// 입력한 금액을 지우고 예산 제한을 해제한다.
  ///
  /// - Parameter sender: 제한 없음 버튼이다.
  @IBAction private func clearBudget(_ sender: UIButton) {
    self.viewModel.apply("", isTime: false)
    self.updateSelections()
  }

  /// 실내 선호를 변경한다.
  ///
  /// - Parameter sender: 실내 선호 스위치다.
  @IBAction private func indoorDidChange(_ sender: UISwitch) {
    self.viewModel.setIndoorPreference(sender.isOn)
  }

  /// 숫자 입력이 유효할 때만 적용을 허용하고 취소 시 이전 조건을 유지한다.
  ///
  /// - Parameter sender: 시간 또는 비용의 직접 입력 버튼이다.
  @IBAction private func editValue(_ sender: UIButton) {
    /// 같은 입력창에서 시간과 비용의 검증 규칙을 구분한다.
    let isTime = sender === self.timeEdit
    /// 현재 입력값의 사본이다.
    let criteria = self.viewModel.criteria
    /// 사용자가 수정할 분 또는 원 단위 값이다.
    let value = isTime ? criteria.time?.minutes : criteria.budget?.maximum

    /// 직접 입력만 담당하는 시스템 입력창이다.
    let alert = UIAlertController(
      title: isTime ? "남은 시간" : "1인 예산 상한",
      message: isTime ? "5~180분 사이에서 5분 단위로 입력하세요."
        : "원 단위로 입력하세요. 0원은 무료, 빈칸은 제한 없음입니다.",
      preferredStyle: .alert
    )

    alert.addTextField { field in
      field.keyboardType = .numberPad
      field.placeholder = isTime ? "분" : "제한 없음"
      field.text = value.map(String.init)
      field.clearButtonMode = .whileEditing
    }
    guard let field = alert.textFields?.first else { return }

    /// 확인한 값만 편집 중인 조건에 반영한다.
    let apply = UIAlertAction(title: "적용", style: .default) { [weak self, weak field] _ in
      guard let self, let field else { return }

      self.viewModel.apply(field.text ?? "", isTime: isTime)
      self.updateSelections()
    }

    field.addAction(UIAction { [weak field, weak apply] _ in
      apply?.isEnabled = QuickSearchConditionsViewModel.accepts(field?.text ?? "", isTime: isTime)
    }, for: .editingChanged)
    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    alert.addAction(apply)
    self.present(alert, animated: true)
  }

  /// 누른 활동의 선택 여부를 전환한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func activityButtonDidTap(_ sender: UIButton) {
    guard let activity = RecommendationCriteria.Activity(rawValue: sender.tag) else { return }

    self.viewModel.toggleActivity(activity)
    self.updateSelections()
  }

  /// 중복 제출을 막고 입력 조건을 전달한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func submitButtonDidTap(_ sender: UIButton) {
    if self.viewModel.requiresNewContract {
      /// 현재 서버가 무시하는 조건을 사용자가 직접 수정하도록 안내한다.
      let alert = UIAlertController(
        title: "현재 지원하는 추천 조건",
        message: "시간은 30분, 60분, 2시간 이상 중에서 선택하고 실내 선호를 꺼 주세요.",
        preferredStyle: .alert
      )

      alert.addAction(UIAlertAction(title: "확인", style: .default))
      self.present(alert, animated: true)
      return
    }
    guard let onSubmit = self.onSubmit, let criteria = self.viewModel.submit() else { return }

    sender.isEnabled = false
    onSubmit(criteria)
  }

  /// 저장된 조건을 컨트롤과 접근성 상태에 반영한다.
  private func updateSelections() {
    /// 직접 입력한 시간이 기본 항목과 일치하면 해당 항목을 선택한다.
    let minutes = self.viewModel.criteria.time?.minutes ?? 30
    /// 제한이 없으면 별도 버튼을 선택하고 금액 선택을 해제한다.
    let cost = self.viewModel.criteria.budget?.maximum
    /// 표시할 시간 항목의 위치다.
    let timeIndex = self.viewModel.visibleMinutes.firstIndex(of: minutes)
    /// 표시할 금액 항목의 위치다.
    let costIndex = cost.flatMap { QuickSearchConditionsViewModel.budgets.firstIndex(of: $0) }
    self.timeControl.selectedSegmentIndex = timeIndex ?? UISegmentedControl.noSegment
    self.budgetControl.selectedSegmentIndex = costIndex ?? UISegmentedControl.noSegment
    self.timeEdit.setTitle(timeIndex == nil ? "\(minutes)분 수정" : "직접 입력", for: .normal)
    if let cost, costIndex == nil {
      self.budgetEdit.configuration?.title = "\(cost.formatted())원 수정"
    } else {
      self.budgetEdit.configuration?.title = "직접 입력"
    }
    self.budgetControl.isEnabled = !self.viewModel.isBudgetLocked
    self.unlimitedButton.backgroundColor = cost == nil ? .routusAccent : .routusPill
    self.unlimitedButton.setTitleColor(cost == nil ? .white : .routusText, for: .normal)
    if cost == nil {
      self.unlimitedButton.accessibilityTraits.insert(.selected)
    } else {
      self.unlimitedButton.accessibilityTraits.remove(.selected)
    }
    self.budgetActions.isHidden = self.viewModel.isBudgetLocked
    self.indoorSwitch.isOn = self.viewModel.criteria.preferIndoor
    self.submitButton.isEnabled = !self.viewModel.didSubmit && self.onSubmit != nil

    for button in self.activityButtons {
      guard let activity = RecommendationCriteria.Activity(rawValue: button.tag) else { continue }

      /// 해당 활동을 현재 조건에서 선택했는지 나타낸다.
      let isSelected = self.viewModel.criteria.activities.contains(activity)
      button.backgroundColor = isSelected ? .routusAccent : .routusPill
      button.setTitleColor(isSelected ? .white : .routusText, for: .normal)
      if isSelected {
        button.accessibilityTraits.insert(.selected)
      } else {
        button.accessibilityTraits.remove(.selected)
      }
    }
  }
}
