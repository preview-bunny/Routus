import UIKit

/// 지도 위 카드와 시트의 경계를 현재 화면 모드에 맞춘다.
extension UIView {
  /// 화면 모드가 바뀔 때마다 레이어에 저장된 고정 색을 갱신한다.
  ///
  /// - Parameters:
  ///   - light: 라이트 모드에서 기존 두께로 유지할 테두리 색이다.
  ///   - lightShadow: 라이트 모드의 그림자 불투명도다. nil이면 그림자를 변경하지 않는다.
  func applyRoutusBorder(light: UIColor? = nil, lightShadow: Float? = 0.12) {
    /// 기존 디자인에서 지정한 테두리 두께다.
    let width = self.layer.borderWidth

    /// 화면 모드에 맞게 외곽선과 그림자를 표시한다.
    ///
    /// - Parameter view: 새 화면 모드가 적용된 뷰다.
    func update(_ view: UIView) {
      /// 지도 바탕과 어두운 카드 사이에 경계가 필요한지 나타낸다.
      let dark = view.traitCollection.userInterfaceStyle == .dark
      /// 현재 모드의 외곽선 색이다.
      let border = dark ? UIColor.white.withAlphaComponent(0.06) : light
      view.layer.borderColor = border?.resolvedColor(with: view.traitCollection).cgColor
      view.layer.borderWidth = dark ? 1 : width
      if let lightShadow {
        view.layer.shadowOpacity = dark ? 0.2 : lightShadow
      }
    }

    update(self)
    self.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
      (view: UIView, _: UITraitCollection) in
      update(view)
    }
  }
}
