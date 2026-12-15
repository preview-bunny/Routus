import UIKit

/// 추천 결과 한 건과 즐겨찾기 동작을 표시한다.
final class RecommendationPreviewCell: UITableViewCell {
  /// 추천 장소의 사진을 표시한다.
  @IBOutlet private weak var photoView: UIImageView!
  /// 추천 활동이나 장소 이름을 제목으로 표시한다.
  @IBOutlet private weak var titleLabel: UILabel!
  /// 장소 이름과 분류를 표시한다.
  @IBOutlet private weak var placeLabel: UILabel!
  /// 예상 소요 시간과 비용을 표시한다.
  @IBOutlet private weak var estimateLabel: UILabel!

  /// 장소의 저장 상태를 표시하는 하트 버튼이다.
  @IBOutlet private weak var favoriteButton: UIButton!
  /// 하트를 누르면 현재 장소의 저장 상태 변경을 요청한다.
  var onToggleFavorite: (() -> Void)?

  /// 즐겨찾기 변경 요청을 목록에 전달한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func favoriteButtonDidTap(_ sender: UIButton) {
    self.onToggleFavorite?()
  }

  /// 저장 상태에 맞게 하트 이미지와 접근성 이름을 바꾼다.
  ///
  /// - Parameter saved: 현재 장소가 즐겨찾기에 저장되었는지 여부.
  func displayFavorite(_ saved: Bool) {
    self.favoriteButton.tintColor = .systemRed
    self.favoriteButton.setImage(UIImage(systemName: saved ? "heart.fill" : "heart"), for: .normal)
    self.favoriteButton.accessibilityLabel = saved ? "즐겨찾기 취소" : "즐겨찾기 저장"
  }

  /// 셀 재사용 시 취소할 사진 로딩 작업이다.
  private var photoTask: Task<Void, Never>?

  /// 셀 배경과 썸네일 모서리를 설정한다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.photoView.layer.cornerRadius = 10
  }

  /// 기존 사진 요청을 취소하고 기본 이미지를 표시한다.
  override func prepareForReuse() {
    super.prepareForReuse()
    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.placeholder
  }

  /// 추천 결과의 활동과 장소 및 예상 정보를 채운다.
  ///
  /// - Parameter place: 화면에 표시하거나 저장할 장소.
  func configure(with place: Place) {
    /// 응답에 추천이 들어오기 전 미리보기에서 사용할 예시다.
    let example = place.recommendation == nil
    /// 활동, 시간, 비용을 표시할 추천 데이터다.
    let recommendation = place.recommendation
      ?? SamplePlaceSearchService.exampleRecommendation(for: place.category)
    self.titleLabel.text = recommendation.activityName
    self.placeLabel.text = "\(place.name) · \(place.category)"
    /// 확인 가능한 시간과 비용을 조합한 문구다.
    let estimate = self.estimate(for: recommendation)
    self.estimateLabel.text = example ? "예시 · \(estimate)" : estimate
    self.estimateLabel.isHidden = self.estimateLabel.text?.isEmpty ?? true
    self.loadPhoto(for: place)
  }

  /// 확인 가능한 시간과 비용을 한 줄로 조합한다.
  ///
  /// - Parameter recommendation: 장소에 연결된 추천 활동. 일반 장소에는 값이 없을 수 있다.
  /// - Returns: 시간과 비용 중 제공된 값들을 이어 붙인 문자열.
  private func estimate(for recommendation: Recommendation) -> String {
    /// 분 단위로 올림한 예상 소요 시간 문구다.
    let duration = recommendation.estimatedDurationSeconds.map { seconds in
      "약 \(Int((Double(seconds) / 60).rounded(.up)))분"
    }
    /// 원 단위의 1인 예상 비용 문구다.
    let cost = recommendation.estimatedCostKRWPerPerson.map { cost in
      "1인 \(cost.formatted())원"
    }
    return [duration, cost].compactMap { $0 }.joined(separator: " · ")
  }

  /// 이전 사진 요청을 취소하고 현재 장소 사진을 불러온다.
  ///
  /// - Parameter place: 사진을 표시할 장소.
  private func loadPhoto(for place: Place) {
    self.photoTask?.cancel()
    self.photoView.image = PlacePhoto.bundled(
      category: place.category,
      url: place.details?.imageURL
    )
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.photoView.image = image
    }
  }
}
