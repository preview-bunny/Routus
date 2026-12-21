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
      guard let base = UIFont(name: selectedFace.rawValue, size: size) else { return original }

      return UIFontMetrics(forTextStyle: style).scaledFont(for: base, compatibleWith: traits)
    }

    return UIFont(name: selectedFace.rawValue, size: original.pointSize) ?? original
  }
}
