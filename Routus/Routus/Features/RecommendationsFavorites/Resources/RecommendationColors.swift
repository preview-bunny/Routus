import UIKit

extension UIColor {
  static let recommendationCanvas = UIColor { traits in
    if traits.userInterfaceStyle == .dark {
      return UIColor(red: 0.14, green: 0.15, blue: 0.12, alpha: 1)
    }
    return UIColor(red: 0.98, green: 0.963, blue: 0.918, alpha: 1)
  }

  static let recommendationPaper = UIColor { traits in
    if traits.userInterfaceStyle == .dark {
      return UIColor(red: 0.26, green: 0.25, blue: 0.17, alpha: 1)
    }
    return UIColor(red: 0.985, green: 0.951, blue: 0.831, alpha: 1)
  }

  static let recommendationPill = UIColor { traits in
    if traits.userInterfaceStyle == .dark {
      return UIColor(red: 0.24, green: 0.28, blue: 0.18, alpha: 1)
    }
    return UIColor(red: 0.927, green: 0.934, blue: 0.833, alpha: 1)
  }

  static let recommendationAccent = UIColor(red: 0.32, green: 0.47, blue: 0.15, alpha: 1)

  static let recommendationTint = UIColor { traits in
    if traits.userInterfaceStyle == .dark {
      return UIColor(red: 0.72, green: 0.83, blue: 0.47, alpha: 1)
    }
    return .recommendationAccent
  }

  static let recommendationRating = UIColor { traits in
    if traits.userInterfaceStyle == .dark {
      return UIColor(red: 1, green: 0.76, blue: 0.36, alpha: 1)
    }
    return UIColor(red: 0.61, green: 0.35, blue: 0.08, alpha: 1)
  }
}
