import UIKit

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
