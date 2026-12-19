import UIKit

/// 실제 활동을 마친 사용자가 시간과 평가를 직접 확인하는 시트다.
final class ActivityReviewViewController: UIViewController {
  /// 진행 중인 활동명이다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 활동을 선택한 장소다.
  @IBOutlet private weak var placeLabel: UILabel!
  /// 이동을 제외한 현장 시간을 분으로 입력한다.
  @IBOutlet private weak var minutesField: UITextField!
  /// 선택적으로 지출을 원 단위로 입력한다.
  @IBOutlet private weak var costField: UITextField!
  /// 긍정 평가를 선택한다.
  @IBOutlet private weak var goodButton: UIButton!
  /// 보통 평가를 선택한다.
  @IBOutlet private weak var normalButton: UIButton!
  /// 완료를 명시적으로 저장한다.
  @IBOutlet private weak var saveButton: UIButton!

  /// 전환 시 확인한 실행과 저장 동작이다.
  var viewModel: ActivityReviewViewModel?

  /// 예상 시간과 예상 금액을 실제 값으로 미리 채우지 않는다.
  override func viewDidLoad() {
    super.viewDidLoad()
    guard let model = self.viewModel else {
      self.saveButton.isEnabled = false
      return
    }
    self.activityLabel.text = model.execution.activityName
    self.placeLabel.text = model.execution.placeName
    self.renderRating()
    self.saveButton.bottomAnchor.constraint(
      lessThanOrEqualTo: self.view.keyboardLayoutGuide.topAnchor,
      constant: -12
    ).isActive = true
    /// 숫자 키보드를 입력 완료 전에 내릴 수 있는 도구 막대다.
    let toolbar = UIToolbar()
    toolbar.items = [
      UIBarButtonItem(systemItem: .flexibleSpace),
      UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.endInput))
    ]
    toolbar.sizeToFit()
    self.minutesField.inputAccessoryView = toolbar
    self.costField.inputAccessoryView = toolbar
  }

  /// 현재 입력을 유지한 채 키보드만 닫는다.
  @objc private func endInput() {
    self.view.endEditing(true)
  }

  /// 저장 전까지 평가 선택을 바꿀 수 있다.
  ///
  /// - Parameter sender: 사용자가 선택한 평가 버튼이다.
  @IBAction private func rate(_ sender: UIButton) {
    self.endInput()
    self.viewModel?.rating = sender === self.goodButton ? .good : .normal
    self.renderRating()
  }

  /// 선택한 평가만 강조하고 음성 안내에도 선택 상태를 전달한다.
  private func renderRating() {
    for button in [self.goodButton, self.normalButton].compactMap({ $0 }) {
      /// 이 버튼이 나타내는 평가다.
      let rating: ActivityCompletion.Rating = button === self.goodButton ? .good : .normal
      /// 사용자가 직접 선택한 항목인지 나타낸다.
      let selected = self.viewModel?.rating == rating
      button.configuration?.titleLineBreakMode = .byWordWrapping
      button.configuration?.baseBackgroundColor = selected ? .routusAccent : .routusPill
      button.configuration?.baseForegroundColor = selected ? .white : .routusText
      if selected {
        button.accessibilityTraits.insert(.selected)
      } else {
        button.accessibilityTraits.remove(.selected)
      }
    }
  }

  /// 진행 기록과 예약을 그대로 둔 채 입력 화면만 닫는다.
  @IBAction private func close() {
    self.dismiss(animated: true)
  }

  /// 직접 입력한 시간과 평가를 확인하고 기록한다.
  @IBAction private func save() {
    self.submit(cancelling: false)
  }

  /// 기록과 알림에 미칠 영향을 안내하고 취소 여부를 확인한다.
  @IBAction private func confirmCancellation() {
    self.endInput()
    /// 완료 기록을 생성하지 않고 진행을 해제하는 확인창이다.
    let alert = UIAlertController(
      title: "활동을 취소할까요?",
      message: "활동 기록을 남기지 않고 종료 알림도 해제해요.",
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "계속 진행", style: .cancel))
    alert.addAction(UIAlertAction(title: "활동 취소", style: .destructive) { [weak self] _ in
      self?.submit(cancelling: true)
    })
    self.present(alert, animated: true)
  }

  /// 처리 중 중복 입력을 차단하고 실패 시 입력한 값을 유지한다.
  ///
  /// - Parameter cancelling: 사용자가 취소를 확인한 경우에만 참이다.
  private func submit(cancelling: Bool) {
    guard let model = self.viewModel, self.view.isUserInteractionEnabled else { return }
    self.endInput()
    self.view.isUserInteractionEnabled = false
    self.isModalInPresentation = true
    /// 통계에 사용할 실제 완료 버튼 입력 시각이다.
    let now = Date()
    Task {
      defer {
        self.view.isUserInteractionEnabled = true
        self.isModalInPresentation = false
      }
      do {
        if cancelling {
          try await model.cancel()
        } else {
          try await model.complete(
            minutes: self.minutesField.text ?? "",
            cost: self.costField.text ?? "",
            at: now
          )
        }
        self.close()
      } catch ActivityReviewViewModel.Issue.minutes {
        self.showRoutusMessage("활동 시간을 1~180분 사이의 정수로 입력해 주세요.")
      } catch ActivityReviewViewModel.Issue.cost {
        self.showRoutusMessage("지출은 0원 이상 숫자만 입력하거나 비워 두세요.")
      } catch ActivityReviewViewModel.Issue.rating {
        self.showRoutusMessage("활동 평가를 선택해 주세요.")
      } catch ActivityReviewViewModel.Issue.changed {
        self.showRoutusMessage("진행 중인 활동이 바뀌었어요. 창을 닫고 다시 확인해 주세요.")
      } catch {
        self.showRoutusMessage("저장하지 못했어요. 다시 시도해 주세요.")
      }
    }
  }
}
