import UIKit

/// 최근 검색어 한 줄이다.
final class RecentSearchCell: UITableViewCell {
  /// 셀 재사용 식별자다.
  static let reuseIdentifier = "RecentSearchCell"

  /// 최근 검색어 문구다.
  @IBOutlet private weak var titleLabel: UILabel!

  /// 스토리보드에서 셀을 불러온 뒤 배경과 선택 스타일을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
  }

  /// 최근 검색어를 행에 표시한다.
  ///
  /// - Parameter keyword: 표시할 최근 검색어.
  func configure(with keyword: String) {
    self.titleLabel.text = keyword
    self.isAccessibilityElement = true
    self.accessibilityLabel = "최근 검색어 \(keyword)"
    self.accessibilityHint = "이 검색어로 다시 검색합니다"
    self.accessibilityTraits = .button
  }
}
