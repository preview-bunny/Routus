import UIKit

/// 일반 상세와 추천 상세에서 사진 위에 표시하는 원형 글래스 버튼이다.
final class PlaceDetailHeaderButton: GlassButton {
  /// 두 화면의 버튼에 동일한 크기와 굵기의 아이콘을 적용한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.configuration?.contentInsets = .zero
    self.configuration?.preferredSymbolConfigurationForImage =
      UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
  }

  /// 저장 상태에 맞춰 하트 모양과 다음 동작의 접근성 이름을 함께 갱신한다.
  ///
  /// - Parameter isSaved: 현재 장소가 즐겨찾기에 저장되어 있으면 참이다.
  func showFavorite(isSaved: Bool) {
    /// 저장한 장소는 채운 하트로 구별한다.
    let symbol = isSaved ? "heart.fill" : "heart"
    self.configuration?.image = UIImage(systemName: symbol)?
      .withTintColor(.routusFavorite, renderingMode: .alwaysOriginal)
    self.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 저장"
  }
}
