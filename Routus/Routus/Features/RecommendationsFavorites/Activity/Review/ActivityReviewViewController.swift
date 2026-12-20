import UIKit

/// 실제 활동을 마친 사용자가 시간과 평가를 직접 확인하는 시트다.
final class ActivityReviewViewController: UIViewController {
  /// 진행 중인 활동명이다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 활동을 선택한 장소다.
  @IBOutlet private weak var placeLabel: UILabel!
  /// 작은 화면에서 입력란을 키보드 위로 이동할 영역이다.
  @IBOutlet private weak var scrollView: UIScrollView!
  /// 자주 사용하는 활동 시간 선택지다.
  @IBOutlet private weak var durationStack: UIStackView!
  /// 큰 글씨에서는 평가를 세로로 배치한다.
  @IBOutlet private weak var ratingStack: UIStackView!
  /// 저장에 필요한 다음 입력 또는 저장 결과를 안내한다.
  @IBOutlet private weak var hintLabel: UILabel!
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
    self.saveButton.configuration?.titleLineBreakMode = .byWordWrapping
    self.activityLabel.accessibilityTraits.insert(.header)
    for field in [self.minutesField, self.costField].compactMap({ $0 }) {
      field.attributedPlaceholder = NSAttributedString(
        string: field.placeholder ?? "",
        attributes: [.foregroundColor: UIColor.secondaryLabel]
      )
      field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
      field.leftViewMode = .always
      /// 숫자 입력 후에도 단위를 계속 표시한다.
      let unit = UILabel()
      unit.font = AppFont.preferred(.body)
      unit.adjustsFontForContentSizeCategory = true
      unit.textColor = .routusText
      unit.text = field === self.minutesField ? "분  " : "원  "
      unit.isAccessibilityElement = false
      field.rightView = unit
      field.rightViewMode = .always
      field.addTarget(self, action: #selector(self.refreshForm), for: .editingChanged)
      field.addTarget(self, action: #selector(self.revealInput), for: .editingDidBegin)
    }
    self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
      (screen: ActivityReviewViewController, _: UITraitCollection) in
      screen.updateLayout()
    }
    self.updateLayout()
    self.refreshForm()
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

  /// 접근성 글자 크기에서 버튼 제목이 잘리지 않도록 한 줄에 하나씩 표시한다.
  private func updateLayout() {
    /// 큰 글씨를 사용하는지 확인한다.
    let large = self.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    self.durationStack.axis = large ? .vertical : .horizontal
    self.ratingStack.axis = large ? .vertical : .horizontal
  }

  /// 키보드와 저장 영역의 위치가 바뀐 뒤에도 편집 중인 입력란을 보여 준다.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    self.revealInput()
  }

  /// 입력을 시작하거나 키보드가 바뀔 때 현재 필드로 스크롤한다.
  @objc private func revealInput() {
    guard let field = [self.minutesField, self.costField].compactMap({ $0 })
      .first(where: { $0.isFirstResponder }) else { return }
    /// 입력란 위아래에 여백을 둔다.
    let rect = field.convert(field.bounds, to: self.scrollView).insetBy(dx: 0, dy: -8)
    self.scrollView.scrollRectToVisible(rect, animated: false)
  }

  /// 선택한 분 수를 직접 입력란에도 반영해 다시 수정할 수 있게 한다.
  ///
  /// - Parameter sender: 분 단위 시간이 태그로 지정된 버튼이다.
  @IBAction private func pickDuration(_ sender: UIButton) {
    self.endInput()
    self.minutesField.text = String(sender.tag)
    self.refreshForm()
  }

  /// 저장 전까지 평가 선택을 바꿀 수 있다.
  ///
  /// - Parameter sender: 사용자가 선택한 평가 버튼이다.
  @IBAction private func rate(_ sender: UIButton) {
    self.endInput()
    self.viewModel?.rating = sender === self.goodButton ? .good : .normal
    self.refreshForm()
  }

  /// 시간과 평가를 체크 표시와 음성으로 구분한다.
  ///
  /// - Parameters:
  ///   - button: 시간 또는 평가 선택지다.
  ///   - selected: 현재 입력과 일치하는지 나타낸다.
  private func style(_ button: UIButton, selected: Bool) {
    /// 공통 선택 버튼의 색상과 간격을 사용한다.
    var configuration = UIButton.Configuration.selectionChip(
      title: button.configuration?.title ?? "",
      isSelected: selected
    )
    configuration.titleLineBreakMode = .byWordWrapping
    configuration.image = selected ? UIImage(systemName: "checkmark") : nil
    configuration.imagePadding = 4
    button.configuration = configuration
    if selected {
      button.accessibilityTraits.insert(.selected)
    } else {
      button.accessibilityTraits.remove(.selected)
    }
  }

  /// 입력한 값을 즉시 확인하고 저장 버튼 위에 다음 행동을 안내한다.
  @objc private func refreshForm() {
    guard let model = self.viewModel else { return }
    /// 빈 값과 잘못 입력한 값을 구분한다.
    let minutes = (self.minutesField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    for case let button as UIButton in self.durationStack.arrangedSubviews {
      self.style(button, selected: Int(minutes) == button.tag)
    }
    self.style(self.goodButton, selected: model.rating == .good)
    self.style(self.normalButton, selected: model.rating == .normal)

    self.saveButton.isEnabled = false
    self.hintLabel.textColor = .secondaryLabel
    do {
      _ = try model.validatedInput(minutes: minutes, cost: self.costField.text ?? "")
      self.saveButton.isEnabled = true
      if model.execution.reminder.status == "scheduled",
        let fire = model.execution.reminder.fireAt, fire > Date() {
        self.hintLabel.text = "활동을 기록하고 예약된 종료 알림을 해제해요."
      } else {
        self.hintLabel.text = "저장한 활동은 마이페이지에서 볼 수 있어요."
      }
    } catch {
      switch error {
      case .minutes where minutes.isEmpty:
        self.hintLabel.text = model.rating == nil
          ? "활동 시간과 평가를 선택해 주세요."
          : "활동 시간을 선택하거나 입력해 주세요."
      case .minutes:
        self.hintLabel.text = "활동 시간은 1~180분 사이의 정수로 입력해 주세요."
        self.hintLabel.textColor = .systemRed
      case .cost:
        self.hintLabel.text = "지출은 0 이상의 숫자로 입력하거나 비워 두세요."
        self.hintLabel.textColor = .systemRed
      case .rating:
        self.hintLabel.text = "활동이 어땠는지 선택해 주세요."
      case .changed:
        self.hintLabel.text = "진행 중인 활동을 다시 확인해 주세요."
      }
    }
    self.saveButton.accessibilityHint = self.hintLabel.text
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
        /// 기록과 취소를 다른 결과로 안내한다.
        let message = cancelling ? "활동을 취소했어요" : "내 활동 기록에 저장했어요"
        /// 시트가 사라진 뒤에도 결과가 표시될 화면이다.
        let presenter = self.presentingViewController
        self.dismiss(animated: true) {
          guard let view = presenter?.viewIfLoaded else { return }
          ResultBanner.show(message, in: view) { icon in
            /// 완료와 취소의 결과를 구분하는 상징이다.
            let image = UIImageView(image: UIImage(systemName: cancelling ? "xmark" : "checkmark"))
            image.tintColor = .label
            image.contentMode = .scaleAspectFit
            image.frame = icon.bounds
            image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            icon.addSubview(image)
          }
        }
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
