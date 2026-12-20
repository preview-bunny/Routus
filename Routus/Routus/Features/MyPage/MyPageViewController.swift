import CoreLocation
import UIKit

/// 마이페이지 메뉴와 표시 환경 설정을 같은 화면에서 보여준다.
final class MyPageViewController: UIViewController {
  /// 로그인 없이 표시하는 마이페이지 제목이다.
  @IBOutlet private weak var pageTitle: UILabel!
  /// 프로필의 기본 이름이다.
  @IBOutlet private weak var nickname: UILabel!
  /// 프로필 소개 문구다.
  @IBOutlet private weak var profileNote: UILabel!
  /// 기존 활동 기록 메뉴의 제목이다.
  @IBOutlet private weak var activityTitle: UILabel!
  /// 이번 달 완료 횟수와 시간을 안내한다.
  @IBOutlet private weak var activityOverview: UILabel!
  /// 내 활동 기록 화면으로 이동한다.
  @IBOutlet private weak var activityButton: UIButton!
  /// 기존 AI 추천 설정 메뉴의 제목이다.
  @IBOutlet private weak var recommendationTitle: UILabel!
  /// 기존 AI 추천 설정 메뉴의 보조 문구다.
  @IBOutlet private weak var recommendationValue: UILabel!
  /// 기존 AI 추천 설정 메뉴의 버튼이다.
  @IBOutlet private weak var recommendationButton: UIButton!
  /// 기존 계정 정보 메뉴의 제목이다.
  @IBOutlet private weak var accountTitle: UILabel!
  /// 기존 계정 정보 메뉴의 버튼이다.
  @IBOutlet private weak var accountButton: UIButton!

  /// 설정 목록의 제목이다.
  @IBOutlet private weak var settingsHeading: UILabel!
  /// 테마 항목의 이름이다.
  @IBOutlet private weak var themeTitle: UILabel!
  /// 현재 테마의 이름이다.
  @IBOutlet private weak var themeValue: UILabel!
  /// 테마 선택 메뉴를 여는 버튼이다.
  @IBOutlet private weak var themeButton: UIButton!
  /// 언어 항목의 이름이다.
  @IBOutlet private weak var languageTitle: UILabel!
  /// 현재 앱에서 선택한 언어의 이름이다.
  @IBOutlet private weak var languageValue: UILabel!
  /// 언어 선택 메뉴를 여는 버튼이다.
  @IBOutlet private weak var languageButton: UIButton!
  /// 글자 크기 항목의 이름이다.
  @IBOutlet private weak var textSizeTitle: UILabel!
  /// 현재 글자 크기의 이름이다.
  @IBOutlet private weak var textSizeValue: UILabel!
  /// 글자 크기 선택 메뉴를 여는 버튼이다.
  @IBOutlet private weak var textSizeButton: UIButton!
  /// 위치 권한 항목의 이름이다.
  @IBOutlet private weak var locationTitle: UILabel!
  /// iOS가 보고한 현재 위치 권한 상태다.
  @IBOutlet private weak var locationValue: UILabel!
  /// iOS 설정에서 위치 권한을 변경하는 경로다.
  @IBOutlet private weak var locationSettingsHint: UILabel!
  /// iOS의 Routus 설정을 여는 버튼이다.
  @IBOutlet private weak var locationButton: UIButton!
  /// 통합 화면 또는 독립 미리보기에서 공유할 활동 저장소다.
  var activityStore: FileActivityStore?
  /// 별도 월간 화면이 연결되면 집계와 표시할 월을 전달한다.
  var onShowMonth: ((MonthlySummary, Date) -> Void)?
  /// 활동 기록 화면에 동일한 저장소를 전달한다.
  private let historyCoordinator = ActivityHistoryCoordinator()

  /// 지도에서도 사용하는 위치 권한 조회 서비스다.
  var locationAuthorization: LocationAuthorizing?
  /// 선택 언어에 맞춰 공용 탭 이름을 갱신하는 동작이다.
  var onLanguageChange: (() -> Void)?

  /// 목록의 표시 상태를 적용하고 설정 앱에서 돌아오는 일을 감지한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.render()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.refreshLocationStatus),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
  }

  /// 내비게이션 바를 숨기고 현재 권한을 표시한다.
  ///
  /// - Parameter animated: 전환 애니메이션을 사용할지 여부다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(true, animated: animated)
    self.refreshLocationStatus()
    self.refreshActivity()
  }

  /// 진행 카드에서 사용한 저장소를 우선하여 이번 달 요약을 갱신한다.
  private func refreshActivity() {
    if self.activityStore == nil { self.activityStore = try? FileActivityStore.shared.get() }
    self.configurePreferenceMenu()
    self.activityOverview.isAccessibilityElement = false
    self.activityOverview.text = self.activityStore.map {
      ActivityHistoryViewModel(store: $0, date: Date()).overview
    } ?? "활동 기록을 읽지 못했어요"
    self.activityButton.accessibilityValue = self.activityOverview.text
  }

  /// 읽기 실패를 완료 기록이 없는 상태와 구분한다.
  ///
  /// - Parameters:
  ///   - identifier: 스토리보드의 전환 이름이다.
  ///   - sender: 전환을 요청한 버튼이다.
  /// - Returns: 기록 전환은 저장소가 있을 때만 허용한다.
  override func shouldPerformSegue(withIdentifier identifier: String, sender: Any?) -> Bool {
    if identifier == "showHistory", self.activityStore == nil {
      self.showRoutusMessage("활동 기록을 열지 못했어요.")
      return false
    }
    return super.shouldPerformSegue(withIdentifier: identifier, sender: sender)
  }

  /// 활동 기록 목록과 월간 요약 연결을 준비한다.
  ///
  /// - Parameters:
  ///   - segue: 기록 목록으로 연결한 전환이다.
  ///   - sender: 내 활동 기록 버튼이다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard let history = segue.destination as? ActivityHistoryViewController,
      let store = self.activityStore else { return }
    self.historyCoordinator.prepare(history, store: store, onShowMonth: self.onShowMonth)
  }

  /// 기존 추천 설정 행에 기기 내 동의 상태와 기록 관리 메뉴를 표시한다.
  private func configurePreferenceMenu() {
    /// 저장소 오류를 미동의로 표시하지 않는다.
    guard let store = self.activityStore else {
      self.recommendationValue.text = "기록을 읽지 못했어요"
      self.recommendationButton.isEnabled = false
      return
    }
    self.recommendationButton.isEnabled = true
    /// 메뉴를 열기 전에도 현재 상태를 확인할 수 있다.
    let enabled = store.usesPreferences
    self.recommendationValue.text = enabled ? "취향 반영 켬" : "취향 반영 꺼짐"
    self.recommendationButton.accessibilityValue = self.recommendationValue.text
    /// 켜기 전에 전송 범위를 안내하고 철회는 바로 반영한다.
    let toggle = UIAction(title: enabled ? "취향 반영 끄기" : "취향 반영 켜기") { [weak self] _ in
      if enabled {
        self?.changePreferences(false)
      } else {
        self?.confirmPreferenceChange(deleting: false)
      }
    }
    /// 활동 기록 삭제는 별도 확인 후에만 실행한다.
    let clear = UIAction(title: "활동 기록 전체 삭제", attributes: .destructive) { [weak self] _ in
      self?.confirmPreferenceChange(deleting: true)
    }
    self.recommendationButton.menu = UIMenu(children: [toggle, clear])
    self.recommendationButton.showsMenuAsPrimaryAction = true
  }

  /// 취향 분석에 사용하는 범위와 삭제 후 유지할 항목을 구분해 안내한다.
  ///
  /// - Parameter deleting: 전체 삭제 확인이면 참이다.
  private func confirmPreferenceChange(deleting: Bool) {
    /// 동의 또는 삭제를 취소하면 기존 상태를 유지한다.
    let alert = UIAlertController(
      title: deleting ? "활동 기록을 모두 삭제할까요?" : "추천에 내 취향을 반영할까요?",
      message: deleting
        ? "완료 기록, 평가, 지출, 관심 없음과 취향 점수를 지우고 취향 반영을 꺼요. "
          + "즐겨찾기, 진행 중인 활동, 알림 예약과 환경 설정은 유지돼요. 삭제 후 복구할 수 없어요."
        : "최근 90일의 즐겨찾기 활동, 완료, 평가와 관심 없음을 기기에서 분석해요. "
          + "맞춤 추천을 요청할 때 선호 활동 유형만 최대 2개 전송해요. 언제든 끌 수 있어요.",
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "취소", style: .cancel))
    alert.addAction(UIAlertAction(
      title: deleting ? "전체 삭제" : "취향 반영 켜기",
      style: deleting ? .destructive : .default
    ) { [weak self] _ in
      self?.changePreferences(!deleting, deleting: deleting)
    })
    self.present(alert, animated: true)
  }

  /// 설정을 저장한 뒤 월간 요약과 메뉴를 갱신한다.
  ///
  /// - Parameters:
  ///   - enabled: 변경할 취향 반영 상태다.
  ///   - deleting: 완료 기록까지 지울지 나타낸다.
  private func changePreferences(_ enabled: Bool, deleting: Bool = false) {
    guard let store = self.activityStore else { return }
    do {
      if deleting {
        try store.clearHistory()
      } else {
        try store.setPreferencesEnabled(enabled)
      }
      self.refreshActivity()
    } catch {
      self.showRoutusMessage("변경 사항을 저장하지 못했어요. 다시 시도해 주세요.")
    }
  }

  /// 기존 메뉴를 누르면 준비 중 안내를 보여준다.
  ///
  /// - Parameter sender: 메뉴 행에 연결된 버튼이다.
  @IBAction private func menuRowDidTap(_ sender: UIButton) {
    /// 선택한 행의 이름과 안내를 담은 경고 창이다.
    let alert = UIAlertController(
      title: sender.accessibilityLabel,
      message: MyPagePreferences.text("menu.pending"),
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: MyPagePreferences.text("menu.ok"), style: .default))
    self.present(alert, animated: true)
  }

  /// 위치 권한을 변경할 수 있는 iOS 설정을 연다.
  ///
  /// - Parameter sender: 위치 권한 행의 버튼이다.
  @IBAction private func locationButtonDidTap(_ sender: UIButton) {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
  }

  /// 권한 조회 결과를 현재 언어로 표시한다.
  @objc private func refreshLocationStatus() {
    /// iOS에서 마지막으로 읽은 앱의 위치 권한 상태다.
    let status = self.locationAuthorization?.authorizationStatus
    /// 현재 상태에 대응하는 현지화 이름이다.
    let key: String
    switch status {
    case .authorizedAlways: key = "location.always"
    case .authorizedWhenInUse: key = "location.whenInUse"
    case .denied: key = "location.denied"
    case .restricted: key = "location.restricted"
    case .notDetermined: key = "location.notDetermined"
    default: key = "location.unknown"
    }
    self.locationValue.text = MyPagePreferences.text(key)
    self.locationButton.accessibilityValue = self.locationValue.text
  }

  /// 저장된 값으로 스토리보드의 표시와 선택 메뉴를 갱신한다.
  private func render() {
    self.pageTitle.text = MyPagePreferences.text("page.title")
    self.nickname.text = MyPagePreferences.text("profile.nickname")
    self.profileNote.text = MyPagePreferences.text("profile.note")
    self.settingsHeading.text = MyPagePreferences.text("settings.title")
    self.configureRow(title: self.activityTitle, button: self.activityButton, key: "menu.activity")
    self.configureRow(
      title: self.recommendationTitle,
      button: self.recommendationButton,
      key: "menu.recommendation"
    )
    self.configurePreferenceMenu()
    self.recommendationValue.isAccessibilityElement = false
    self.recommendationButton.accessibilityValue = self.recommendationValue.text
    self.configureRow(title: self.accountTitle, button: self.accountButton, key: "menu.account")
    self.configureRow(title: self.themeTitle, button: self.themeButton, key: "settings.theme")
    self.configureRow(
      title: self.languageTitle,
      button: self.languageButton,
      key: "settings.language"
    )
    self.configureRow(
      title: self.textSizeTitle,
      button: self.textSizeButton,
      key: "settings.textSize"
    )
    self.configureRow(
      title: self.locationTitle,
      button: self.locationButton,
      key: "settings.location"
    )
    self.locationValue.isAccessibilityElement = false
    self.locationSettingsHint.text = MyPagePreferences.text("location.settingsHint")
    self.locationButton.accessibilityHint = self.locationSettingsHint.text
    self.configureMenus()
    self.refreshLocationStatus()
  }

  /// 각 버튼에 현재 선택과 가능한 옵션을 연결한다.
  private func configureMenus() {
    self.setMenu(
      on: self.themeButton,
      label: self.themeValue,
      options: MyPagePreferences.Theme.allCases,
      selection: MyPagePreferences.theme,
      key: "theme"
    ) { [weak self] theme in
      MyPagePreferences.theme = theme
      MyPagePreferences.applyToConnectedWindows()
      self?.render()
    }
    self.setMenu(
      on: self.languageButton,
      label: self.languageValue,
      options: MyPagePreferences.Language.allCases,
      selection: MyPagePreferences.language,
      key: "language"
    ) { [weak self] language in
      MyPagePreferences.language = language
      self?.onLanguageChange?()
      self?.render()
    }
    self.setMenu(
      on: self.textSizeButton,
      label: self.textSizeValue,
      options: MyPagePreferences.TextSize.allCases,
      selection: MyPagePreferences.textSize,
      key: "textSize"
    ) { [weak self] size in
      MyPagePreferences.textSize = size
      MyPagePreferences.applyToConnectedWindows()
      self?.render()
    }
  }

  /// 행 이름을 표시하고 화면 읽기에서 버튼을 한 번만 읽도록 한다.
  ///
  /// - Parameters:
  ///   - title: 목록에 보이는 이름 레이블이다.
  ///   - button: 행 전체를 누를 수 있는 버튼이다.
  ///   - key: 목록 이름의 현지화 키다.
  private func configureRow(title: UILabel, button: UIButton, key: String) {
    title.text = MyPagePreferences.text(key)
    title.isAccessibilityElement = false
    button.accessibilityLabel = title.text
  }

  /// 한 옵션만 선택하는 UIKit 팝업 메뉴를 설정 행에 붙인다.
  ///
  /// - Parameters:
  ///   - button: 메뉴를 여는 버튼이다.
  ///   - label: 현재 선택을 보여주는 레이블이다.
  ///   - options: 메뉴에 표시할 옵션의 목록이다.
  ///   - selection: 현재 사용하는 옵션이다.
  ///   - key: 옵션 문구에 붙는 현지화 키의 접두사다.
  ///   - onSelect: 사용자가 선택한 옵션을 적용하는 동작이다.
  private func setMenu<Option: RawRepresentable & Equatable>(
    on button: UIButton,
    label: UILabel,
    options: [Option],
    selection: Option,
    key: String,
    onSelect: @escaping (Option) -> Void
  ) where Option.RawValue == String {
    label.text = MyPagePreferences.text("\(key).\(selection.rawValue)")
    label.isAccessibilityElement = false
    button.accessibilityValue = label.text
    button.showsMenuAsPrimaryAction = true
    button.menu = UIMenu(options: .singleSelection, children: options.map { option in
      UIAction(
        title: MyPagePreferences.text("\(key).\(option.rawValue)"),
        state: option == selection ? .on : .off
      ) { _ in onSelect(option) }
    })
  }
}
