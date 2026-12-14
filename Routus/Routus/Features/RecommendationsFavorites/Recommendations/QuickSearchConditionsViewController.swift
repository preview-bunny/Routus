import UIKit

final class QuickSearchConditionsViewController: UIViewController {
  @IBOutlet private weak var timeControl: UISegmentedControl!
  @IBOutlet private weak var budgetControl: UISegmentedControl!
  @IBOutlet private var activityButtons: [UIButton]!
  @IBOutlet private weak var submitButton: UIButton!

  var viewModel = QuickSearchConditionsViewModel()
  var onSubmit: ((RecommendationCriteria) -> Void)?

  override func viewDidLoad() {
    super.viewDidLoad()
    self.navigationItem.title = "AI 추천"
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
      button.isSelected = self.viewModel.criteria.activities.contains(activity)
      button.backgroundColor = button.isSelected ? .routusGreen : .secondarySystemBackground
      button.setTitleColor(button.isSelected ? .white : .label, for: .normal)
      button.layer.cornerRadius = 16
      if button.isSelected {
        button.accessibilityTraits.insert(.selected)
      } else {
        button.accessibilityTraits.remove(.selected)
      }
    }
  }
}

extension UIColor {
  static var routusGreen: UIColor {
    UIColor(red: 0.29, green: 0.39, blue: 0.15, alpha: 1)
  }
}
