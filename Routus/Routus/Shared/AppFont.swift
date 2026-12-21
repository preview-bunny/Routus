import UIKit

/// 앱 글꼴과 해당 파일을 읽지 못했을 때 사용할 시스템 글꼴을 관리한다.
enum AppFont {
  /// 본문과 강조 텍스트에 사용할 메이플스토리체의 PostScript 이름이다.
  enum Face: String {
    /// 기본 본문과 보조 텍스트의 굵기다.
    case light = "MaplestoryLight"
    /// 제목과 강조 텍스트의 굵기다.
    case bold = "MaplestoryBold"
  }

  /// 지정한 크기와 굵기에 대응하는 앱 글꼴을 만든다.
  ///
  /// - Parameters:
  ///   - size: 글자 크기(포인트)다.
  ///   - weight: 기존 시스템 글꼴의 굵기다.
  /// - Returns: 메이플스토리체 또는 같은 크기와 굵기의 시스템 글꼴이다.
  static func font(size: CGFloat, weight: UIFont.Weight) -> UIFont {
    /// 사용자 지정 글꼴이 없을 때 사용할 시스템 글꼴이다.
    let original = UIFont.systemFont(ofSize: size, weight: weight)
    return self.matching(original)
  }

  /// 시스템 텍스트 스타일과 글자 크기 설정에 맞는 앱 글꼴을 만든다.
  ///
  /// - Parameters:
  ///   - style: UIKit 텍스트 스타일이다.
  ///   - traits: 글자 크기 설정을 읽을 화면 특성이다.
  /// - Returns: 글자 크기 설정이 반영된 앱 글꼴이다.
  static func preferred(
    _ style: UIFont.TextStyle,
    compatibleWith traits: UITraitCollection? = nil
  ) -> UIFont {
    return self.matching(
      UIFont.preferredFont(forTextStyle: style, compatibleWith: traits),
      scales: true,
      compatibleWith: traits
    )
  }

  /// 기존 글꼴의 크기, 강조 여부와 글자 크기 조절 방식을 앱 글꼴에 반영한다.
  ///
  /// - Parameters:
  ///   - original: 화면에 지정된 기본 글꼴이다.
  ///   - face: 명시적으로 사용할 굵기다. 생략하면 기존 글꼴에서 결정한다.
  ///   - scales: 원래 글꼴에 설정된 Dynamic Type 스타일을 유지할지 여부다.
  ///   - traits: 글자 크기 설정을 읽을 화면 특성이다.
  /// - Returns: 대응하는 앱 글꼴이며 파일을 읽지 못하면 기존 글꼴이다.
  static func matching(
    _ original: UIFont,
    face: Face? = nil,
    scales: Bool = false,
    compatibleWith traits: UITraitCollection? = nil
  ) -> UIFont {
    if let current = Face(rawValue: original.fontName), face == nil || face == current {
      return original
    }

    /// 글자 크기 조절과 제목 구분에 사용할 기존 텍스트 스타일이다.
    let style = (original.fontDescriptor.object(forKey: .textStyle) as? String)
      .map { UIFont.TextStyle(rawValue: $0) }

    /// 시스템 글꼴의 굵기를 읽는 데 사용할 속성이다.
    let fontTraits = original.fontDescriptor.object(forKey: .traits)
      as? [UIFontDescriptor.TraitKey: Any]

    /// 기존 글꼴에 기록된 굵기 값이다.
    let weight = fontTraits?[.weight] as? CGFloat ?? UIFont.Weight.regular.rawValue
    /// 큰 제목의 위계를 굵기 차이로도 표현할 타이틀 스타일이다.
    let titleStyles: [UIFont.TextStyle] = [.largeTitle, .title1, .title2, .title3, .headline]

    /// 본문과 강조 텍스트에 사용할 실제 메이플스토리체 굵기다.
    let emphasizesText = weight >= UIFont.Weight.medium.rawValue
      || style.map(titleStyles.contains) == true

    /// 호출자가 지정한 굵기를 우선 사용한다.
    let selectedFace = face ?? (emphasizesText ? .bold : .light)

    if scales, let style {
      /// Dynamic Type의 기본 글자 크기 설정이다.
      let standard = UITraitCollection(preferredContentSizeCategory: .large)
      /// 시스템 설정으로 크기를 조절하기 전의 기준 글자 크기다.
      let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: standard).pointSize
      guard
        let base = UIFont(name: selectedFace.rawValue, size: size)
      else {
        return original
      }

      return UIFontMetrics(forTextStyle: style).scaledFont(for: base, compatibleWith: traits)
    }

    return UIFont(name: selectedFace.rawValue, size: original.pointSize) ?? original
  }
}

/// 스토리보드가 지정한 텍스트 스타일을 앱 글꼴로 표시하는 레이블이다.
final class RoutusLabel: UILabel {
  /// 스토리보드에서 불러온 크기와 Dynamic Type 설정을 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.font = AppFont.matching(
      self.font,
      scales: self.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}

/// 일반 제목과 버튼 설정에 정의된 제목에 앱 글꼴을 적용한다.
class RoutusButton: UIButton {
  /// 스토리보드에서 지정한 주요 동작의 제목에 굵은 글꼴을 적용할지 나타낸다.
  @IBInspectable var emphasizesTitle = false

  /// 스토리보드가 지정한 글꼴과 버튼 설정을 반영한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    // 고정된 버튼 안에서 아이콘이 글자 크기를 따라 커지거나 여백에 눌리지 않게 한다.
    if var style = self.configuration,
      (style.image ?? self.currentImage)?.isSymbolImage == true,
      style.title?.isEmpty != false,
      style.attributedTitle?.characters.isEmpty != false,
      style.subtitle?.isEmpty != false,
      style.attributedSubtitle?.characters.isEmpty != false {
      self.traitOverrides.preferredContentSizeCategory = .large
      style.contentInsets = .zero
      style.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
        pointSize: 18,
        weight: .semibold
      )
      self.configuration = style
    }
    if self.configuration == nil, let label = self.titleLabel, let original = label.font {
      label.font = AppFont.matching(
        original,
        face: self.emphasizesTitle ? .bold : nil,
        scales: label.adjustsFontForContentSizeCategory,
        compatibleWith: self.traitCollection
      )
    }
    self.setNeedsUpdateConfiguration()
  }

  /// 버튼 설정이 바뀔 때 제목과 부제의 색상 등 기존 속성을 유지하며 글꼴을 설정한다.
  override func updateConfiguration() {
    super.updateConfiguration()
    guard
      var configuration = self.configuration,
      configuration.titleTextAttributesTransformer == nil
    else {
      return
    }

    configuration.titleTextAttributesTransformer = Self.fontTransformer(
      face: .bold,
      fallback: self.titleLabel?.font ?? .systemFont(ofSize: 17)
    )
    configuration.subtitleTextAttributesTransformer = Self.fontTransformer(
      face: .light,
      fallback: .preferredFont(forTextStyle: .footnote)
    )
    self.configuration = configuration
  }

  /// UIKit이 해석한 버튼 글자 속성을 받아 글꼴을 바꾸는 변환을 만든다.
  ///
  /// - Parameters:
  ///   - face: 제목이나 부제에 적용할 굵기다.
  ///   - fallback: 설정이 글꼴을 전달하지 않을 때 사용할 기본 글꼴이다.
  /// - Returns: 버튼 제목 또는 부제에 적용하는 글자 속성 변환이다.
  private static func fontTransformer(
    face: AppFont.Face,
    fallback: UIFont
  ) -> UIConfigurationTextAttributesTransformer {
    return UIConfigurationTextAttributesTransformer { attributes in
      /// 기존 속성을 복사하고 글꼴만 바꾼다.
      var result = attributes
      result.font = AppFont.matching(attributes.font ?? fallback, face: face)
      return result
    }
  }
}

/// 스토리보드의 단일 줄 입력창에 앱 글꼴을 적용한다.
final class RoutusTextField: UITextField {
  /// 입력값과 자리 표시자에 쓰이는 기본 글꼴을 바꾼다.
  override func awakeFromNib() {
    super.awakeFromNib()
    guard let original = self.font else { return }

    self.font = AppFont.matching(
      original,
      scales: self.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}

/// 스토리보드의 여러 줄 입력창에 앱 글꼴을 적용한다.
final class RoutusTextView: UITextView {
  /// 여러 줄 입력창의 글자 크기와 접근성 설정을 유지하며 글꼴을 바꾼다.
  override func awakeFromNib() {
    super.awakeFromNib()
    guard let original = self.font else { return }

    self.font = AppFont.matching(
      original,
      scales: self.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}

/// 검색창 내부의 시스템 입력 필드에 앱 글꼴을 적용한다.
final class RoutusSearchBar: UISearchBar {
  /// 검색 입력값과 자리 표시자에 쓰이는 기본 글꼴을 바꾼다.
  override func awakeFromNib() {
    super.awakeFromNib()
    guard let original = self.searchTextField.font else { return }

    self.searchTextField.font = AppFont.matching(
      original,
      face: .light,
      scales: self.searchTextField.adjustsFontForContentSizeCategory,
      compatibleWith: self.traitCollection
    )
  }
}

/// 선택 컨트롤의 텍스트를 앱 글꼴로 표시한다.
final class RoutusSegmentedControl: UISegmentedControl {
  /// 선택 여부에 따라 기존 텍스트 속성을 유지하며 글꼴을 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    for state in [UIControl.State.normal, .selected] {
      /// 현재 상태에서 사용 중인 글자 속성이다.
      var attributes = self.titleTextAttributes(for: state) ?? [:]

      /// UIKit이 제공하는 상태별 기본 글꼴이다.
      let original = attributes[.font] as? UIFont
        ?? .systemFont(ofSize: 13, weight: state == .selected ? .semibold : .medium)

      attributes[.font] = AppFont.matching(
        original,
        face: state == .selected ? .bold : .light
      )
      self.setTitleTextAttributes(attributes, for: state)
    }
  }

  /// 상태별 제목 글꼴을 유지하면서 제목 색을 바꾼다.
  ///
  /// - Parameters:
  ///   - color: 제목에 사용할 색이다.
  ///   - state: 색을 적용할 컨트롤 상태다.
  func setTitleColor(_ color: UIColor, for state: UIControl.State) {
    /// 지정한 상태의 제목 글꼴과 기타 속성이다.
    var attributes = self.titleTextAttributes(for: state) ?? [:]
    attributes[.foregroundColor] = color
    self.setTitleTextAttributes(attributes, for: state)
  }
}
