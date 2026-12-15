import UIKit

/// 검색 결과 시트의 장소 행.
final class PlaceResultCell: UITableViewCell {
  /// 셀 재사용 식별자.
  static let reuseIdentifier = "PlaceResultCell"

  /// 장소 주소.
  /// 카테고리와 직선거리.
  /// 장소 이름.
  /// 장소 사진을 표시하는 이미지 뷰.
  /// 지도에서 선택된 장소를 표시하는 배경.
  @IBOutlet private weak var selectionHighlightView: UIView!
  @IBOutlet private weak var iconImageView: UIImageView!
  @IBOutlet private weak var nameLabel: UILabel!
  @IBOutlet private weak var metaLabel: UILabel!
  @IBOutlet private weak var addressLabel: UILabel!

  /// 결과 행 우측에서 저장 상태를 바꾸는 버튼입니다.
  private let favoriteButton = UIButton(type: .system)
  /// 현재 행에 해당하는 즐겨찾기 전환 동작입니다.
  private var onToggleFavorite: (() -> Void)?
  /// 행이 재사용되면 취소할 사진 요청이다.
  private var photoTask: Task<Void, Never>?

  /// 스토리보드에서 셀을 불러온 뒤 배경과 선택 스타일을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
    self.selectionStyle = .none
    self.favoriteButton.frame.size = CGSize(width: 44, height: 44)
    self.favoriteButton.addAction(UIAction { [weak self] _ in
      self?.onToggleFavorite?()
    }, for: .touchUpInside)
    self.iconImageView.contentMode = .scaleAspectFill
    if let container = self.iconImageView.superview {
      container.clipsToBounds = true
      NSLayoutConstraint.activate([
        self.iconImageView.widthAnchor.constraint(equalTo: container.widthAnchor),
        self.iconImageView.heightAnchor.constraint(equalTo: container.heightAnchor)
      ])
    }
  }

  /// 행을 다시 쓰기 전에 이전 장소의 저장 동작을 해제합니다.
  override func prepareForReuse() {
    super.prepareForReuse()
    self.onToggleFavorite = nil
    self.photoTask?.cancel()
    self.iconImageView.image = nil
    self.accessoryView = nil
    self.accessibilityCustomActions = nil
  }

  /// 저장소가 연결된 행에 하트와 저장 동작을 설정합니다.
  ///
  /// - Parameters:
  ///   - saved: 장소가 즐겨찾기에 저장되어 있으면 참입니다.
  ///   - onToggle: 하트를 눌렀을 때 실행할 동작입니다.
  func configureFavorite(saved: Bool, onToggle: (() -> Void)?) {
    self.onToggleFavorite = onToggle
    self.accessoryView = onToggle == nil ? nil : self.favoriteButton
    self.displayFavorite(saved)
  }

  /// 현재 장소의 빨간 하트 모양과 화면 읽기 동작을 갱신합니다.
  ///
  /// - Parameter saved: 장소가 즐겨찾기에 저장되어 있으면 참입니다.
  func displayFavorite(_ saved: Bool) {
    /// 저장 상태를 나타내는 아이콘 이름입니다.
    let symbol = saved ? "heart.fill" : "heart"
    /// 하트를 누르면 실행할 동작의 이름입니다.
    let title = saved ? "즐겨찾기 취소" : "즐겨찾기에 저장"
    self.favoriteButton.setImage(
      UIImage(systemName: symbol)?.withTintColor(.systemRed, renderingMode: .alwaysOriginal),
      for: .normal
    )
    self.favoriteButton.accessibilityLabel = title
    self.accessibilityCustomActions = self.onToggleFavorite.map { toggle in
      [UIAccessibilityCustomAction(name: title) { _ in
        toggle()
        return true
      }]
    }
  }

  /// 장소 정보와 선택 상태를 행에 표시한다.
  ///
  /// - Parameters:
  ///   - place: 표시할 장소.
  ///   - isSelected: 지도에서 선택된 장소인지 여부.
  func configure(with place: Place, isSelected: Bool) {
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
