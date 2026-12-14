import UIKit

extension UIColor {
  static let recommendationRating = UIColor { traits in
    if traits.userInterfaceStyle == .dark {
      return UIColor(red: 1, green: 0.76, blue: 0.36, alpha: 1)
    }
    return UIColor(red: 0.61, green: 0.35, blue: 0.08, alpha: 1)
  }
}
