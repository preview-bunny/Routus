import UIKit

/// 검색 결과 시트의 장소 행.
final class PlaceResultCell: UITableViewCell {
  /// 셀 재사용 식별자.
  static let reuseIdentifier = "PlaceResultCell"

  /// 지도에서 선택된 장소를 표시하는 배경.
  @IBOutlet private weak var selectionHighlightView: UIView!
  /// 장소 사진을 표시하는 이미지 뷰.
  @IBOutlet private weak var iconImageView: UIImageView!
  /// 장소 이름.
  @IBOutlet private weak var nameLabel: UILabel!
  /// 카테고리와 직선거리.
  @IBOutlet private weak var metaLabel: UILabel!
  /// 장소 주소.
  @IBOutlet private weak var addressLabel: UILabel!

  /// 추천 결과에 연결된 활동 이름을 표시한다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 추천 활동의 예상 소요 시간과 1인 가격을 표시한다.
  @IBOutlet private weak var recommendationDetailsLabel: UILabel!
  /// 결과 행의 장소를 즐겨찾기에 추가하거나 취소한다.
  @IBOutlet private weak var favoriteButton: UIButton!
  /// 하트 동작을 제공하지 않는 행에서 버튼 자리의 너비를 조정한다.
  @IBOutlet private weak var favoriteButtonWidth: NSLayoutConstraint!

  /// 현재 셀의 장소를 저장하거나 취소하는 동작이다.
  private var onFavorite: (() -> Void)?
  /// 재사용 전에 취소할 장소 사진 조회 작업이다.
  private var photoTask: Task<Void, Never>?

  /// 스토리보드에서 셀을 불러온 뒤 배경과 선택 스타일을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
    self.selectionStyle = .none
    self.iconImageView.contentMode = .scaleAspectFill
    if let container = self.iconImageView.superview {
      container.clipsToBounds = true
      NSLayoutConstraint.activate([
        self.iconImageView.widthAnchor.constraint(equalTo: container.widthAnchor),
        self.iconImageView.heightAnchor.constraint(equalTo: container.heightAnchor)
      ])
    }
  }

  /// 재사용 전에 이전 장소의 하트 동작과 사진 조회를 해제한다.
  override func prepareForReuse() {
    super.prepareForReuse()
    self.onFavorite = nil
    self.photoTask?.cancel()
    self.iconImageView.image = nil
    self.accessibilityCustomActions = nil
  }

  /// 장소 정보와 선택 상태를 행에 표시한다.
  ///
  /// - Parameters:
  ///   - place: 표시할 장소.
  ///   - mode: 장소가 검색된 모드.
  ///   - isSelected: 지도에서 선택된 장소인지 여부.
  ///   - isSaved: 즐겨찾기에 저장됐는지 여부.
  ///   - onFavorite: 결과 행의 즐겨찾기 버튼을 눌렀을 때 실행할 동작.
  func configure(
    with place: Place,
    mode: PlaceSearchMode,
    isSelected: Bool,
    isSaved: Bool,
    onFavorite: (() -> Void)?
  ) {
    self.onFavorite = onFavorite
    self.activityLabel.text = mode == .conditions ? place.recommendation?.activityName : nil
    self.activityLabel.isHidden = self.activityLabel.text == nil
    self.recommendationDetailsLabel.text =
      mode == .conditions ? self.detailsText(for: place) : nil
    self.recommendationDetailsLabel.isHidden = self.recommendationDetailsLabel.text == nil
    self.favoriteButtonWidth.constant = onFavorite == nil ? 0 : 44
    self.favoriteButton.isHidden = onFavorite == nil
    self.showFavorite(isSaved: isSaved)
    self.nameLabel.text = place.name
    self.loadPhoto(for: place)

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
    let summary = [
      place.name, meta.joined(separator: ", "), place.details?.address,
      self.activityLabel.text, self.recommendationDetailsLabel.text,
    ].compactMap { $0 }.joined(separator: ", ")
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

  /// 추천의 예상 소요 시간과 장소의 1인 가격을 표시한다.
  ///
  /// - Parameter place: 추천 목록에 표시할 장소다.
  /// - Returns: 제공된 시간과 가격의 문구이며 둘 다 없으면 nil을 반환한다.
  private func detailsText(for place: Place) -> String? {
    /// 서버에서 받은 추천 활동의 예상 소요 시간이다.
    let timeText = place.recommendation?.durationText.map { "소요 \($0)" }
    /// 실제 가격을 우선하고, 예상 비용만 있으면 이를 예상 값으로 알린다.
    let priceText = place.details?.priceKRWPerPerson.map { _ in
      PlaceDetailViewModel(place: PlaceDetail(place)).priceText
    } ?? place.recommendation?.costText.map { "예상 \($0)" }
    /// 실제로 제공된 항목만 표시한다.
    let values = [timeText, priceText].compactMap { $0 }
    return values.isEmpty ? nil : values.joined(separator: " · ")
  }

  /// 즐겨찾기 버튼의 아이콘과 화면 읽기용 이름을 갱신한다.
  ///
  /// - Parameter isSaved: 현재 장소가 즐겨찾기에 저장됐는지 여부.
  private func showFavorite(isSaved: Bool) {
    /// 빨간색으로 표시할 현재 저장 상태의 하트 이미지다.
    let image = UIImage(systemName: isSaved ? "heart.fill" : "heart")?
      .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    self.favoriteButton.setImage(image, for: .normal)
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 추가"
  }

  /// 결과 행의 저장 또는 취소를 요청한다.
  ///
  /// - Parameter sender: 사용자가 누른 즐겨찾기 버튼.
  @IBAction private func favoriteDidTap(_ sender: UIButton) {
    self.onFavorite?()
  }

  /// 지도에서 선택된 마커와 같은 장소임을 행 배경으로 구분한다.
  func setMarkerSelected(_ isSelected: Bool) {
    self.selectionHighlightView.isHidden = !isSelected
  }

  /// 사진을 받기 전 카테고리별 임시 사진을 표시한다.
  ///
  /// - Parameter place: 행에 표시할 장소다.
  private func loadPhoto(for place: Place) {
    self.photoTask?.cancel()
    self.iconImageView.image = PlacePhoto.bundled(
      category: place.category,
      url: place.details?.imageURL
    )
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.iconImageView.image = image
    }
  }
}
