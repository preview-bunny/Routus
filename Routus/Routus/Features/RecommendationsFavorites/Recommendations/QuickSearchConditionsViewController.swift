import UIKit

final class QuickSearchConditionsViewController: UIViewController {
  @IBOutlet private weak var timeControl: UISegmentedControl!
  @IBOutlet private weak var budgetControl: UISegmentedControl!
  @IBOutlet private var activityButtons: [UIButton]!
  @IBOutlet private weak var submitButton: UIButton!
  @IBOutlet private weak var questionCard: UIView!
  @IBOutlet private weak var questionLabel: UILabel!

  var viewModel = QuickSearchConditionsViewModel()
  var onSubmit: ((RecommendationCriteria) -> Void)?

  override func viewDidLoad() {
    super.viewDidLoad()
    self.navigationItem.title = "AI 추천"
    self.view.backgroundColor = .recommendationCanvas
    self.questionCard.backgroundColor = .recommendationPaper
    self.questionCard.layer.cornerRadius = 14
    self.questionLabel.textColor = .label
    self.timeControl.selectedSegmentTintColor = .recommendationPill
    self.budgetControl.selectedSegmentTintColor = .recommendationPill
    var submit = UIButton.Configuration.prominentGlass()
    submit.title = "이 조건으로 추천받기"
    submit.baseBackgroundColor = .recommendationAccent
    self.submitButton.configuration = submit
    self.updateSelections()
  }

  @IBAction private func timeDidChange(_ sender: UISegmentedControl) {
    self.viewModel.criteria.time = .init(rawValue: sender.selectedSegmentIndex)
  }

  @IBAction private func budgetDidChange(_ sender: UISegmentedControl) {
    self.viewModel.criteria.budget = .init(rawValue: sender.selectedSegmentIndex)
  }

  @IBAction private func activityButtonDidTap(_ sender: UIButton) {
    guard let activity = RecommendationCriteria.Activity(rawValue: sender.tag) else { return }
    self.viewModel.toggleActivity(activity)
    self.updateSelections()
  }

  @IBAction private func submitButtonDidTap(_ sender: UIButton) {
    guard let onSubmit = self.onSubmit, let criteria = self.viewModel.submit() else { return }
    sender.isEnabled = false
    onSubmit(criteria)
  }

  private func updateSelections() {
    self.timeControl.selectedSegmentIndex =
      self.viewModel.criteria.time?.rawValue ?? UISegmentedControl.noSegment
    self.budgetControl.selectedSegmentIndex =
      self.viewModel.criteria.budget?.rawValue ?? UISegmentedControl.noSegment
    self.submitButton.isEnabled = !self.viewModel.didSubmit && self.onSubmit != nil

    for button in self.activityButtons {
      guard let activity = RecommendationCriteria.Activity(rawValue: button.tag) else { continue }
      let isSelected = self.viewModel.criteria.activities.contains(activity)
      button.backgroundColor = isSelected ? .recommendationAccent : .recommendationPill
      button.setTitleColor(isSelected ? .white : .label, for: .normal)
      button.layer.cornerRadius = 16
      if isSelected {
        button.accessibilityTraits.insert(.selected)
      } else {
        button.accessibilityTraits.remove(.selected)
      }
    }
  }
}
