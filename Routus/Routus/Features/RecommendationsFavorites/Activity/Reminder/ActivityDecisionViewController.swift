import UIKit

/// 활동 결정을 확인하고 종료 알림을 한 번 설정하는 시트다.
final class ActivityDecisionViewController: UIViewController {
  /// 저장 전 취소는 상세에 남고 저장 후에는 진행 카드를 연다.
  ///
  /// - Parameter banner: 저장과 알림 처리가 성공한 경우에만 표시할 안내다.
  private func closeSheet(banner: ResultBanner? = nil) {
    /// 지도 복귀로 상세 화면이 사라져도 안내를 유지할 창이다.
    let window = self.view.window
    /// 알림 실패 뒤 닫기를 눌러도 저장된 활동은 지도에 반영한다.
    let completion = self.viewModel?.saved == nil ? nil : self.onSaved
    self.dismiss(animated: true) {
      completion?()
      if let window {
        banner?.show(in: window)
      }
    }
  }

  /// 저장된 알림 기준에 맞춰 활동과 예약 결과를 한 번에 안내한다.
  ///
  /// - Parameter model: 저장과 예약이 끝난 활동 결정 상태다.
  /// - Returns: 예약 실패나 미확정 상태에서는 성공 안내를 생략한다.
  private func successBanner(for model: ActivityDecisionViewModel) -> ResultBanner? {
    guard
      let reminder = model.saved?.reminder,
      let choice = ReminderChoice(rawValue: reminder.mode)
    else {
      return nil
    }

    if choice == .off {
      return ResultBanner(
        message: model.isEditing ? "알림을 껐어요" : "활동을 시작했어요",
        symbol: model.isEditing ? "bell.slash" : "checkmark.circle.fill",
        tint: model.isEditing ? .secondaryLabel : .routusAccent
      )
    }
    guard
      reminder.status == "scheduled",
      let fire = reminder.fireAt
    else {
      return nil
    }

    /// 종료 기준과 자투리 시간 마감 기준을 구분한다.
    let timing: String
    switch choice {
    case .end: timing = "종료 시각"
    case .tenBefore: timing = "종료 10분 전"
    case .fiveBefore: timing = "종료 5분 전"
    case .deadlineFiveBefore: timing = "마감 5분 전"
    case .custom: timing = self.clock.string(from: fire)
    case .off: return nil
    }
    /// 미리보기에서는 기기에 실제 알림이 예약된 것으로 안내하지 않는다.
    let prefix = model.isEditing ? "알림을 변경했어요" : "활동을 시작했어요"
    return ResultBanner(
      message: model.isPreview ? "미리보기 저장 · 실제 알림 없음" : "\(prefix) · \(timing) 알림",
      symbol: model.isPreview ? "checkmark.circle.fill" : "bell.fill",
      tint: .routusAccent
    )
  }

  /// 장소와 선택한 활동을 표시한다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 종료 기준 선택지 위에 활동 종료 예정 시각을 표시한다.
  @IBOutlet private weak var timesLabel: UILabel!
  /// 마감 기준 선택지 위에 자투리 시간 마감을 표시한다.
  @IBOutlet private weak var deadlineLabel: UILabel!
  /// 선택한 시각과 시간 오류를 안내한다.
  @IBOutlet private weak var noticeLabel: UILabel!
  /// 직접 지정한 절대 시각을 입력한다.
  @IBOutlet private weak var picker: UIDatePicker!
  /// 시간 기준을 하나만 선택하는 버튼들이다.
  @IBOutlet private var buttons: [UIButton]!
  /// 최종 결정과 재시도를 처리한다.
  @IBOutlet private weak var saveButton: UIButton!
  /// 저장 전 취소와 알림 예약 실패 후 닫기를 구분하는 버튼이다.
  @IBOutlet private weak var cancelButton: UIButton!

  /// 전환 준비 단계에서 주입한 임시 결정이다.
  var viewModel: ActivityDecisionViewModel?
  /// 저장된 활동이 있을 때만 지도 복귀를 요청한다.
  var onSaved: (() -> Void)?
  /// 서울 기준으로 자정 이후에는 날짜를 함께 표시한다.
  private let clock = DateFormatter()

  /// 일정과 선택 가능한 알림 시각을 표시한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    guard
      let model = self.viewModel
    else {
      self.saveButton.isEnabled = false
      return
    }

    self.presentationController?.delegate = self
    self.clock.locale = Locale(identifier: "ko_KR")
    self.clock.timeZone = TimeZone(identifier: "Asia/Seoul")
    self.clock.dateFormat = "M/d HH:mm"
    self.picker.timeZone = self.clock.timeZone
    self.picker.date = model.customDate
    self.activityLabel.text = model.draft.placeName + " · " + model.draft.activityName
    /// 활동 결정 시점에 승인한 고정 일정이다.
    let plan = model.draft.schedule
    self.timesLabel.text = "활동 종료 예정  ·  " + self.clock.string(from: plan.endAt)
    self.deadlineLabel.text = "자투리 시간 마감  ·  " + self.clock.string(from: plan.deadline)
    if model.isEditing {
      self.saveButton.configuration?.title = "알림 변경"
    }
    if model.isPreview {
      self.saveButton.configuration?.title = "미리보기 저장"
    }
    self.render()
  }

  /// 선택한 알림만 강조하고 이미 지난 선택지에는 예약을 허용하지 않는다.
  private func render() {
    guard let model = self.viewModel else { return }

    /// 화면에서 모든 선택지에 공통으로 적용할 현재 시각이다.
    let now = Date()
    /// 예약을 다시 시도할 때는 기존 활동을 교체하지 않는다.
    let retry = model.saved?.reminder.status == "failed"
    for button in self.buttons {
      /// 스토리보드 태그 순서에 해당하는 기준이다.
      let choice = ReminderChoice.allCases[button.tag]
      /// 현재 선택 여부다.
      let selected = choice == model.choice
      button.isEnabled = !retry && (choice == .custom || model.allows(choice, at: now))
      button.configuration?.baseBackgroundColor = selected ? .routusAccent : .routusPill
      button.configuration?.baseForegroundColor = selected ? .white : .routusText
      button.configuration?.titleLineBreakMode = .byWordWrapping
      button.configuration?.titleAlignment = .center
      if selected {
        button.accessibilityTraits.insert(.selected)
      } else {
        button.accessibilityTraits.remove(.selected)
      }
    }
    self.picker.isHidden = model.choice != .custom
    self.picker.isEnabled = !retry
    self.saveButton.isEnabled = model.allows(model.choice, at: now)
    /// 선택 기준에 따라 사용자에게 확인받을 시각이다.
    let fire = model.choice.fireDate(for: model.draft.schedule, custom: model.customDate)
    /// 추정과 미리보기에서는 실제 예약 여부를 구분해 안내한다.
    var notes = [String]()
    if !self.saveButton.isEnabled {
      notes.append("현재 시각 이후부터 마감까지 선택하거나 알림을 꺼 주세요.")
    } else if let fire {
      notes.append("알림 예정  " + self.clock.string(from: fire) + " · 한 번")
    } else {
      notes.append("알림 없이 활동을 저장해요.")
    }
    if model.draft.schedule.isEstimated {
      notes.append("선택 지역 기준 예상 일정이에요.")
    }
    if model.isPreview {
      notes.append("미리보기에서는 실제 알림이 울리지 않아요.")
    }
    if !model.isPreview && !model.isEditing {
      notes.append("저장 후 지도에서 진행 카드를 눌러 길찾기를 시작하세요.")
    }

    self.noticeLabel.text = notes.joined(separator: "\n")
    if retry {
      self.saveButton.configuration?.title = "알림 다시 시도"
      self.cancelButton.accessibilityLabel = "닫기"
      self.noticeLabel.text = self.saveButton.isEnabled
        ? "활동은 저장했어요. 알림을 다시 시도하거나 닫고 지도에서 변경하세요."
        : "알림 시각이 지났어요. 활동은 저장됐어요."
    }
  }

  /// 선택한 기준을 임시 상태에만 반영한다.
  ///
  /// - Parameter sender: 스토리보드에서 누른 기준 버튼이다.
  @IBAction private func selectChoice(_ sender: UIButton) {
    self.viewModel?.choice = ReminderChoice.allCases[sender.tag]
    if self.viewModel?.choice == .custom {
      self.changeTime(self.picker)
    } else {
      self.render()
    }
  }

  /// 직접 입력한 시각을 분 단위로 맞춘다.
  ///
  /// - Parameter sender: 서울 시각을 표시하는 선택기다.
  @IBAction private func changeTime(_ sender: UIDatePicker) {
    /// 자정 직후의 선택을 다음 날로 해석할 기준 시각이다.
    let now = Date()
    /// 자정 전후의 입력은 오늘과 내일 중 마감 범위에 들어오는 날로 해석한다.
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = self.clock.timeZone
    /// 선택한 시·분만 사용해 표시되지 않는 초와 날짜를 제외한다.
    let time = calendar.dateComponents([.hour, .minute], from: sender.date)
    guard
      let custom = calendar.nextDate(after: now, matching: time, matchingPolicy: .strict)
    else {
      return
    }

    self.viewModel?.customDate = custom
    self.render()
  }

  /// 저장하지 않고 시트를 닫는다.
  @IBAction private func cancel() {
    self.closeSheet()
  }

  /// 기존 활동을 교체하거나 추정 기준을 사용할 때만 다시 확인한다.
  @IBAction private func save() {
    guard let model = self.viewModel, !model.isSaving else { return }

    if model.saved != nil || model.isEditing {
      self.submit(replacing: nil)
      return
    }
    guard
      model.previous != nil || model.draft.schedule.isEstimated
    else {
      self.submit(replacing: nil)
      return
    }

    /// 교체할 실행과 추정 여부를 함께 확인한다.
    let alert = UIAlertController(
      title: model.previous == nil ? "예상 일정으로 저장할까요?" : "진행 중인 활동을 바꿀까요?",
      message: model.previous.map { "‘" + $0.activityName + "’ 활동과 기존 알림을 교체해요." }
        ?? "현재 위치 대신 선택한 지역을 기준으로 계산한 일정이에요.",
      preferredStyle: .alert
    )

    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    alert.addAction(UIAlertAction(
      title: model.previous == nil ? "저장" : "교체",
      style: model.previous == nil ? .default : .destructive
    ) { [weak self] _ in
      self?.submit(replacing: model.previous?.executionID)
    })
    self.present(alert, animated: true)
  }

  /// 저장 중에는 중복 입력을 막고 예약 결과에 따라 재시도 또는 닫기를 제공한다.
  ///
  /// - Parameter id: 교체에 동의한 실행 ID이며 처음 저장할 때는 nil이다.
  private func submit(replacing id: UUID?) {
    guard let model = self.viewModel else { return }

    self.isModalInPresentation = true
    self.view.isUserInteractionEnabled = false
    Task {
      defer {
        self.view.isUserInteractionEnabled = true
        self.isModalInPresentation = false
      }

      do {
        /// 저장까지 성공한 활동의 알림 상태다.
        let status = try await model.save(at: Date(), replacing: id)

        switch status {
        case "failed": self.render()
        case "denied":
          self.finish("활동은 저장했어요. 지도에서 진행 카드를 눌러 알림 권한을 허용하고 다시 설정해 주세요.")
        case "elapsed": self.finish("활동은 저장했어요. 알림 시각이 지났어요.")
        case "scheduled", "off": self.closeSheet(banner: self.successBanner(for: model))
        default: self.closeSheet()
        }
      } catch ActivityDecisionViewModel.Issue.expired {
        self.finish("지금은 시간이 부족해요. 더 짧은 활동을 선택해 주세요.")
      } catch ActivityDecisionViewModel.Issue.changed {
        self.finish("진행 중인 활동이 변경됐어요. 다시 확인해 주세요.")
      } catch ActivityDecisionViewModel.Issue.invalidTime {
        self.render()
      } catch ActivityDecisionViewModel.Issue.statusWrite {
        self.finish("활동은 저장했지만 알림 상태를 기록하지 못했어요.")
      } catch {
        self.showRoutusMessage("저장하지 못했어요. 다시 시도해 주세요.")
      }
    }
  }

  /// 결과를 안내한 뒤 임시 설정 화면을 닫는다.
  ///
  /// - Parameter message: 저장 또는 알림 상태에 대한 안내다.
  private func finish(_ message: String) {
    /// 확인 후 닫을 안내 창이다.
    let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default) { [weak self] _ in
      self?.closeSheet()
    })
    self.present(alert, animated: true)
  }
}

/// 예약 실패 후 시트를 쓸어내려도 저장된 활동의 진행 카드로 돌아간다.
extension ActivityDecisionViewController: UIAdaptivePresentationControllerDelegate {
  /// 사용자가 저장 전에 닫은 경우에는 추천 상세를 유지한다.
  ///
  /// - Parameter presentationController: 사용자가 직접 닫은 알림 설정 시트다.
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard self.viewModel?.saved != nil else { return }

    self.onSaved?()
  }
}
