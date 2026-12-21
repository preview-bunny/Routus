import UIKit

/// 추천 화면에서 사용하는 의미별 색상을 제공한다.
extension UIColor {
  /// 평점에 사용할 라이트 및 다크 모드 색상이다.
  static let recommendationRating = UIColor { traits in
    if traits.userInterfaceStyle == .dark {
      return UIColor(red: 1, green: 0.76, blue: 0.36, alpha: 1)
    }
    return UIColor(red: 0.61, green: 0.35, blue: 0.08, alpha: 1)
  }
}
