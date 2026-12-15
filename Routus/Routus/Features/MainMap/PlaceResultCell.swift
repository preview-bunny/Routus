import UIKit

/// 검색 결과 시트의 장소 행.
final class PlaceResultCell: UITableViewCell {
  /// 셀 재사용 식별자.
  static let reuseIdentifier = "PlaceResultCell"

  /// 장소 주소.
  /// 카테고리와 직선거리.
  /// 장소 이름.
  /// 카테고리를 나타내는 아이콘.
  /// 지도에서 선택된 장소를 표시하는 배경.
  @IBOutlet private weak var selectionHighlightView: UIView!
  @IBOutlet private weak var iconImageView: UIImageView!
  @IBOutlet private weak var nameLabel: UILabel!
  @IBOutlet private weak var metaLabel: UILabel!
  @IBOutlet private weak var addressLabel: UILabel!

  /// 추천 결과에 연결된 활동 이름을 표시한다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 추천 장소를 즐겨찾기에 추가하거나 취소한다.
  @IBOutlet private weak var favoriteButton: UIButton!
  /// 추천 외 목록에서는 즐겨찾기 버튼 자리를 접는다.
  @IBOutlet private weak var favoriteButtonWidth: NSLayoutConstraint!

  /// 현재 셀의 장소를 저장하거나 취소하는 동작이다.
  private var onFavorite: (() -> Void)?

  /// 스토리보드에서 셀을 불러온 뒤 배경과 선택 스타일을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
    self.selectionStyle = .none
  }

  /// 장소 정보와 선택 상태를 행에 표시한다.
  ///
  /// - Parameters:
  ///   - place: 표시할 장소.
  ///   - isSelected: 지도에서 선택된 장소인지 여부.
  ///   - isSaved: 즐겨찾기에 저장됐는지 여부.
  ///   - onFavorite: 추천 행의 즐겨찾기 버튼을 눌렀을 때 실행할 동작.
  func configure(
    with place: Place,
    isSelected: Bool,
    isSaved: Bool,
    onFavorite: (() -> Void)?
  ) {
    self.onFavorite = onFavorite
    self.activityLabel.text = onFavorite == nil ? nil : place.recommendation?.activityName
    self.activityLabel.isHidden = self.activityLabel.text == nil
    self.favoriteButtonWidth.constant = onFavorite == nil ? 0 : 44
    self.favoriteButton.isHidden = onFavorite == nil
    self.showFavorite(isSaved: isSaved)
    self.nameLabel.text = place.name
    self.iconImageView.image = UIImage(systemName: Self.symbolName(for: place.category))

    // 거리는 검색 기준점에서 장소까지의 직선거리다.
    /// 카테고리와 거리를 이어 붙일 항목 목록.
    var meta = [place.category]
    if let distance = place.distanceMeters {
      meta.append(PlaceFormatters.distanceText(meters: distance))
    }
    self.metaLabel.text = meta.joined(separator: " · ")
    self.addressLabel.text = place.details?.address
    self.addressLabel.isHidden = place.details?.address == nil
    self.setMarkerSelected(isSelected)

    /// VoiceOver에서 읽어 줄 장소와 활동 정보다.
    let summary = [place.name, meta.joined(separator: ", "), place.details?.address,
                   self.activityLabel.text].compactMap { $0 }.joined(separator: ", ")
    self.accessibilityLabel = summary
    self.accessibilityHint = "장소 상세를 엽니다"
    self.accessibilityTraits = isSelected ? [.button, .selected] : .button
    self.accessibilityCustomActions = onFavorite.map { _ in
      /// 셀 항목과 같은 곳에서 실행할 수 있는 VoiceOver 저장 동작이다.
      let action = UIAccessibilityCustomAction(
        name: self.favoriteButton.accessibilityLabel ?? "즐겨찾기",
        actionHandler: { [weak self] _ in
          self?.onFavorite?()
          return true
        }
      )
      return [action]
    }
    self.isAccessibilityElement = true
  }

  /// 즐겨찾기 버튼의 아이콘과 화면 읽기용 이름을 갱신한다.
  ///
  /// - Parameter isSaved: 현재 장소가 즐겨찾기에 저장됐는지 여부.
  private func showFavorite(isSaved: Bool) {
    self.favoriteButton.setImage(
      UIImage(systemName: isSaved ? "heart.fill" : "heart"),
      for: .normal
    )
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 추가"
  }

  /// 추천 행의 저장 또는 취소를 요청한다.
  ///
  /// - Parameter sender: 사용자가 누른 즐겨찾기 버튼.
  @IBAction private func favoriteDidTap(_ sender: UIButton) {
    self.onFavorite?()
  }

  /// 지도에서 선택된 마커와 같은 장소임을 행 배경으로 구분한다.
  func setMarkerSelected(_ isSelected: Bool) {
    self.selectionHighlightView.isHidden = !isSelected
  }

  /// 카테고리에 어울리는 SF Symbol 이름을 고른다.
  ///
  /// - Parameter category: 장소 카테고리 이름.
  /// - Returns: 카테고리에 맞는 SF Symbol 이름.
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
