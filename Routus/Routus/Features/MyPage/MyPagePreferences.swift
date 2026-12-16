import UIKit

/// 마이페이지에서 선택한 표시 환경을 기기에 보관한다.
enum MyPagePreferences {
  /// 앱 화면에 적용할 모양이다.
  enum Theme: String, CaseIterable {
    /// 기기의 현재 모양을 따른다.
    case system
    /// 앱에 라이트 모드를 적용한다.
    case light
    /// 앱에 다크 모드를 적용한다.
    case dark

    /// 앱 창에 적용할 UIKit 모양이다.
    var interfaceStyle: UIUserInterfaceStyle {
      switch self {
      case .system: return .unspecified
      case .light: return .light
      case .dark: return .dark
      }
    }
  }

  /// 마이페이지와 앱 탭에 사용할 표시 언어다.
  enum Language: String, CaseIterable {
    /// 한국어 번역을 사용한다.
    case korean = "ko"
    /// 영어 번역을 사용한다.
    case english = "en"
  }

  /// 마이페이지의 글자 크기 기준이다.
  enum TextSize: String, CaseIterable {
    /// 작은 시스템 글자 단계에 고정한다.
    case small
    /// 기본 시스템 글자 단계에 고정한다.
    case medium
    /// 큰 글자 단계에 고정한다.
    case large
    /// 기기의 현재 다이나믹 타입 단계에 맞춘다.
    case dynamic

    /// 고정 크기에 사용할 시스템 글자 단계다.
    var category: UIContentSizeCategory? {
      switch self {
      case .small: return .small
      case .medium: return .large
      case .large: return .extraExtraLarge
      case .dynamic: return nil
      }
    }
  }

  /// 저장된 테마이며 처음에는 시스템 모양을 따른다.
  static var theme: Theme {
    get {
      Theme(rawValue: UserDefaults.standard.string(forKey: "appearance.theme") ?? "") ?? .system
    }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "appearance.theme") }
  }

  /// 저장된 언어이며 처음에는 한국어를 사용한다.
  static var language: Language {
    get {
      Language(rawValue: UserDefaults.standard.string(forKey: "appearance.language") ?? "")
        ?? .korean
    }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "appearance.language") }
  }

  /// 저장된 글자 크기이며 처음에는 시스템 글자 크기를 따른다.
  static var textSize: TextSize {
    get {
      TextSize(rawValue: UserDefaults.standard.string(forKey: "appearance.textSize") ?? "")
        ?? .dynamic
    }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "appearance.textSize") }
  }

  /// 선택된 언어의 표시 문자열을 불러온다.
  ///
  /// - Parameter key: 마이페이지 또는 탭에서 사용하는 이름이다.
  /// - Returns: 설정된 언어의 문구다.
  static func text(_ key: String) -> String {
    /// 사용자가 선택한 언어 리소스의 경로다.
    let path = Bundle.main.path(forResource: self.language.rawValue, ofType: "lproj")
    /// 선택 언어의 리소스 번들이다.
    let bundle = path.flatMap { Bundle(path: $0) } ?? .main
    return bundle.localizedString(forKey: key, value: nil, table: "MyPage")
  }

  /// 창에 선택한 테마와 글자 크기 특성을 적용한다.
  ///
  /// - Parameter window: 선택한 표시 환경을 적용할 앱 창이다.
  static func apply(to window: UIWindow) {
    window.overrideUserInterfaceStyle = self.theme.interfaceStyle
    if let category = self.textSize.category {
      window.traitOverrides.preferredContentSizeCategory = category
    } else {
      window.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
    }
  }

  /// 연결된 모든 앱 창에 표시 환경 변경을 반영한다.
  static func applyToConnectedWindows() {
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
      for window in scene.windows {
        self.apply(to: window)
      }
    }
  }
}
