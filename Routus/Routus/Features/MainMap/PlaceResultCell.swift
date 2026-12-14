import UIKit

/// 검색 결과 시트의 장소 행.
final class PlaceResultCell: UITableViewCell {
  static let reuseIdentifier = "PlaceResultCell"

  @IBOutlet private weak var selectionHighlightView: UIView!
  @IBOutlet private weak var iconImageView: UIImageView!
  @IBOutlet private weak var nameLabel: UILabel!
  @IBOutlet private weak var metaLabel: UILabel!
  @IBOutlet private weak var addressLabel: UILabel!

  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
    self.selectionStyle = .none
  }

  func configure(with place: Place, isSelected: Bool) {
    self.nameLabel.text = place.name
    self.iconImageView.image = UIImage(systemName: Self.symbolName(for: place.category))

    // 거리는 검색 기준점에서 장소까지의 직선거리다.
    var meta = [place.category]
    if let distance = place.distanceMeters {
      meta.append(PlaceFormatters.distanceText(meters: distance))
    }
    self.metaLabel.text = meta.joined(separator: " · ")
    self.addressLabel.text = place.details?.address
    self.addressLabel.isHidden = place.details?.address == nil
    self.setMarkerSelected(isSelected)

    self.isAccessibilityElement = true
    self.accessibilityLabel = [place.name, meta.joined(separator: ", "), place.details?.address]
      .compactMap { $0 }
      .joined(separator: ", ")
    self.accessibilityHint = "장소 상세를 엽니다"
    self.accessibilityTraits = isSelected ? [.button, .selected] : .button
  }

  /// 지도에서 선택된 마커와 같은 장소임을 행 배경으로 구분한다.
  func setMarkerSelected(_ isSelected: Bool) {
    self.selectionHighlightView.isHidden = !isSelected
  }

  private static func symbolName(for category: String) -> String {
    switch category {
    case "카페", "커피전문점": return "cup.and.saucer.fill"
    case "미술관", "박물관", "전시", "문화시설": return "building.columns.fill"
    case "공원", "산책로": return "leaf.fill"
    case "한식", "양식", "일식", "중식", "분식", "음식점": return "fork.knife"
    default: return "mappin.and.ellipse"
    }
  }
}
