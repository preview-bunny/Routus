import UIKit

/// 장소 상세와 활동 기록 화면에서 같은 결과 안내를 검사한다.
extension IntegrationChecks {
  /// 창에 붙은 결과 안내마다 카드 안의 문구를 읽는다.
  ///
  /// - Parameter window: 안내를 표시하는 화면의 창이다.
  /// - Returns: 배너별 문구 목록이며 레이블이 없는 배너도 빈 문자열로 집계한다.
  func bannerMessages(in window: UIWindow?) -> [String] {
    guard let window else { return [] }

    return window.subviews
      .compactMap { $0 as? ResultBannerView }
      .map { banner in
        /// 배너의 배경과 구분되는 실제 안내 카드다.
        let card = banner.subviews.first { $0.accessibilityIdentifier == "result.banner" }

        return card?.subviews
          .compactMap { $0 as? UIStackView }
          .flatMap { $0.arrangedSubviews }
          .compactMap { ($0 as? UILabel)?.text }
          .first ?? ""
      }
  }
}
