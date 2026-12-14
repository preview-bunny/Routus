import UIKit

/// 저장한 장소의 사진과 요약 정보를 표시한다.
final class FavoritePlaceCell: UITableViewCell {
  /// 저장 장소의 사진을 보여준다.
  @IBOutlet private weak var photoView: UIImageView!
  /// 장소 이름을 보여준다.
  @IBOutlet private weak var nameLabel: UILabel!
  /// 함께 저장한 추천 활동을 보여준다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 장소 평점을 보여준다.
  @IBOutlet private weak var ratingLabel: UILabel!
  /// 검색 기준점에서의 직선거리를 보여준다.
  @IBOutlet private weak var distanceLabel: UILabel!
  /// 편집 모드에서 선택 여부를 표시한다.
  @IBOutlet private weak var selectionView: UIImageView!

  /// 셀이 재사용될 때 취소할 사진 로딩 작업이다.
  private var photoTask: Task<Void, Never>?

  /// 셀의 배경과 사진 모서리 및 평점 색상을 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.backgroundColor = .clear
    self.photoView.layer.cornerRadius = 9
    self.ratingLabel.textColor = .recommendationRating
  }

  /// 이전 장소의 사진 요청을 취소하고 기본 이미지를 복원한다.
  override func prepareForReuse() {
    super.prepareForReuse()
    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
  }

  /// 즐겨찾기 데이터와 편집 상태를 셀에 반영한다.
  ///
  /// - Parameters:
  ///   - favorite: 표시할 즐겨찾기 항목.
  ///   - isEditing: 다중 선택 편집 모드인지 여부.
  ///   - isMarked: 해당 장소가 삭제 대상으로 선택되었는지 여부.
  func configure(_ favorite: FavoritePlace, isEditing: Bool, isMarked: Bool) {
    /// 셀에 표시할 저장 장소다.
    let place = favorite.place
    self.nameLabel.text = place.name
    self.activityLabel.text = favorite.recommendation?.activityName
    self.activityLabel.isHidden = self.activityLabel.text?.isEmpty ?? true

    self.ratingLabel.text = place.details?.rating.map {
      "★ \($0.formatted(.number.precision(.fractionLength(1))))"
    }
    self.ratingLabel.isHidden = self.ratingLabel.text == nil
    self.distanceLabel.text = place.distanceMeters.map { self.distanceText($0) }
    self.distanceLabel.isHidden = self.distanceLabel.text == nil
    self.showSelection(isEditing: isEditing, isMarked: isMarked)

    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }

  /// 편집용 체크 표시와 접근성 선택 상태를 갱신한다.
  ///
  /// - Parameters:
  ///   - isEditing: 다중 선택 편집 모드인지 여부.
  ///   - isMarked: 해당 장소가 삭제 대상으로 선택되었는지 여부.
  func showSelection(isEditing: Bool, isMarked: Bool) {
    self.selectionView.isHidden = !isEditing
    /// 선택 상태에 대응하는 체크 상자 이미지 이름이다.
    let symbol = isMarked ? "checkmark.square.fill" : "square"
    /// 체크 상자의 크기와 굵기를 지정한다.
    let configuration = UIImage.SymbolConfiguration(pointSize: 21, weight: .medium)
    self.selectionView.image = UIImage(systemName: symbol, withConfiguration: configuration)
    self.selectionView.tintColor = isMarked ? .routusTint : .tertiaryLabel
    self.accessibilityTraits = isEditing && isMarked ? [.button, .selected] : .button
  }

  /// 거리를 미터 또는 킬로미터로 표시한다.
  ///
  /// - Parameter meters: 검색 기준점에서의 직선거리(미터).
  /// - Returns: 거리에 따라 미터 또는 킬로미터 단위를 붙인 문자열.
  private func distanceText(_ meters: Int) -> String {
    if meters < 1_000 {
      return "\(meters.formatted())m"
    }
    /// 킬로미터로 환산해 소수 한 자리로 표시한 값이다.
    let kilometers = (Double(meters) / 1_000).formatted(.number.precision(.fractionLength(1)))
    return "\(kilometers)km"
  }
}
