import UIKit

/// 검색 결과 시트에서 장소와 추천 활동을 표시하는 행이다.
final class PlaceResultCell: UITableViewCell {
  /// 셀 재사용 식별자다.
  static let reuseIdentifier = "PlaceResultCell"

  /// 추천 행의 배경이다.
  @IBOutlet private weak var cardView: UIView!
  /// 지도에서 선택된 장소를 표시하는 배경이다.
  @IBOutlet private weak var selectionHighlightView: UIView!
  /// 장소 사진을 표시하는 이미지 뷰다.
  @IBOutlet private weak var iconImageView: UIImageView!
  /// 장소 이름이다.
  @IBOutlet private weak var nameLabel: UILabel!
  /// 카테고리와 직선거리다.
  @IBOutlet private weak var metaLabel: UILabel!
  /// 장소 주소다.
  @IBOutlet private weak var addressLabel: UILabel!

  /// 추천 활동 이름이다.
  @IBOutlet private weak var activityLabel: UILabel!
  /// 추천 활동의 총 시간과 1인 비용이다.
  @IBOutlet private weak var priceLabel: UILabel!
  /// 안내할 때 잠깐 이동하는 행의 내용이다.
  @IBOutlet private weak var bodyStack: UIStackView!
  /// 스와이프 방향과 동작 이름을 알려 주는 안내다.
  @IBOutlet private weak var swipeHint: UIButton!
  /// 결과 행의 장소를 즐겨찾기에 추가하거나 취소한다.
  @IBOutlet private(set) weak var favoriteButton: UIButton!

  /// 안내 중 사용자가 조작할 수 있게 복귀 애니메이션만 지연한다.
  private var hintTask: Task<Void, Never>?

  /// 현재 장소에 대한 관심 없음 선택을 시트에 전달한다.
  private var onHidePlace: (() -> Void)?
  /// 현재 셀의 장소를 저장하거나 취소하는 동작이다.
  private var onFavorite: (() -> Void)?
  /// 재사용 전에 취소할 장소 사진 조회 작업이다.
  private var photoTask: Task<Void, Never>?

  /// 재사용 전에 이전 장소의 하트 동작과 사진 조회를 해제한다.
  override func prepareForReuse() {
    super.prepareForReuse()
    self.resetSwipeHint()
    self.onFavorite = nil
    self.onHidePlace = nil
    FavoriteToast.stopFeedback(on: self.favoriteButton)
    self.photoTask?.cancel()
    self.iconImageView.image = nil
    self.accessibilityCustomActions = nil
  }

  // MARK: - 결과 표시

  /// 장소 정보와 선택 상태를 행에 표시한다.
  ///
  /// - Parameters:
  ///   - place: 표시할 장소.
  ///   - isRecommendation: 추천 활동을 표시할지 여부다.
  ///   - isSelected: 지도에서 선택된 장소인지 여부.
  ///   - isSaved: 즐겨찾기에 저장됐는지 여부.
  ///   - onHidePlace: 관심 없음을 눌렀을 때 실행할 동작이다.
  ///   - onFavorite: 결과 행의 즐겨찾기 버튼을 눌렀을 때 실행할 동작.
  func configure(
    with place: Place,
    isRecommendation: Bool = false,
    isSelected: Bool,
    isSaved: Bool,
    onHidePlace: (() -> Void)? = nil,
    onFavorite: (() -> Void)?
  ) {
    self.onHidePlace = onHidePlace
    self.onFavorite = onFavorite
    self.configureContent(
      with: place,
      isRecommendation: isRecommendation,
      showsFavorite: onFavorite != nil
    )
    self.showFavorite(isSaved: isSaved)
    self.loadPhoto(for: place)
    self.setMarkerSelected(isSelected)

    /// 추천 카드에 표시된 활동이다.
    let activity = isRecommendation ? place.recommendation : nil
    /// VoiceOver에서 읽어 줄 장소와 활동 정보다.
    var labels: [UILabel] = [self.nameLabel, self.metaLabel, self.addressLabel]
    if activity != nil {
      labels = [self.activityLabel, self.nameLabel, self.priceLabel]
    }
    self.accessibilityLabel = labels
      .filter { !$0.isHidden }
      .compactMap(\.text)
      .joined(separator: ", ")
    self.accessibilityHint = activity == nil ? "장소 상세를 엽니다" : "추천 상세를 엽니다"
    self.isAccessibilityElement = true
  }

  /// 카드의 표시와 높이 측정에 같은 문구와 버튼 배치를 적용한다.
  ///
  /// - Parameters:
  ///   - place: 표시할 장소다.
  ///   - isRecommendation: 추천 활동을 표시할지 여부다.
  ///   - showsFavorite: 즐겨찾기 버튼을 표시할지 나타낸다.
  func configureContent(
    with place: Place,
    isRecommendation: Bool,
    showsFavorite: Bool
  ) {
    self.favoriteButton.isHidden = !showsFavorite

    /// 활동이 포함된 추천 행에만 표시할 정보다.
    let activity = isRecommendation ? place.recommendation : nil
    self.cardView.isHidden = activity == nil
    self.activityLabel.isHidden = activity == nil
    self.priceLabel.isHidden = activity == nil
    self.metaLabel.isHidden = activity != nil
    if let activity {
      self.activityLabel.text = activity.activityName
      self.priceLabel.text = self.summary(for: place, activity: activity)
    }

    self.nameLabel.text = place.name

    /// 검색 기준점에서의 직선거리와 카테고리를 담는다.
    var meta = [place.category]
    if let distance = place.distanceMeters {
      meta.append("직선 \(PlaceFormatters.distanceText(meters: distance))")
    }
    self.metaLabel.text = meta.joined(separator: " · ")
    self.addressLabel.text = place.details?.address
    self.addressLabel.isHidden = activity != nil || place.details?.address == nil
  }

  /// 총 시간이 없는 응답은 도보와 현장 시간이 모두 확인된 경우에만 합산한다.
  ///
  /// - Parameters:
  ///   - place: 추천 장소다.
  ///   - activity: 시간과 비용을 담은 추천 활동이다.
  /// - Returns: 한 행에 표시할 시간과 가격 요약이다.
  private func summary(for place: Place, activity: Recommendation) -> String {
    /// 편도 도보와 현장 활동을 합친 초 단위 시간이다.
    let total = activity.totalDurationSeconds ?? activity.walkingDurationSeconds.flatMap { walk in
      activity.estimatedDurationSeconds.map { walk + $0 }
    }

    /// 추천에 등록된 필수 비용이며 이전 응답에서는 장소 가격을 사용한다.
    let price = activity.estimatedCostKRWPerPerson
      ?? (activity.activityID == nil ? place.details?.priceKRWPerPerson : nil)

    /// 가격 미확인과 무료를 구분한 비용 문구다.
    let cost = price.flatMap { value -> String? in
      guard
        value >= 0
      else {
        return nil
      }

      return value == 0 ? "무료" : "1인 \(value.formatted())원"
    } ?? "가격 미확인"

    guard
      let total,
      total >= 0
    else {
      return cost
    }

    return "총 \(Int(ceil(Double(total) / 60)))분 · \(cost)"
  }

  /// 즐겨찾기 버튼의 아이콘과 화면 읽기용 이름을 갱신한다.
  ///
  /// - Parameter isSaved: 현재 장소가 즐겨찾기에 저장됐는지 여부.
  func showFavorite(isSaved: Bool) {
    /// 빨간색으로 표시할 현재 저장 상태의 하트 이미지다.
    let image = UIImage(systemName: isSaved ? "heart.fill" : "heart")?
      .withTintColor(.systemRed, renderingMode: .alwaysOriginal)

    self.favoriteButton.setImage(image, for: .normal)
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 추가"
    self.accessibilityCustomActions = self.onFavorite.map { _ in
      /// 셀 항목과 같은 곳에서 실행할 수 있는 VoiceOver 저장 동작이다.
      let action = UIAccessibilityCustomAction(
        name: self.favoriteButton.accessibilityLabel ?? "즐겨찾기",
        actionHandler: { [weak self] _ in
          self?.onFavorite?()
          return true
        }
      )

      guard
        let hide = self.onHidePlace
      else {
        return [action]
      }

      /// 화면 읽기 사용자도 동일한 장소를 숨길 수 있다.
      let dismiss = UIAccessibilityCustomAction(name: "관심 없음") { _ in
        hide()
        return true
      }

      return [action, dismiss]
    }
  }

  /// 첫 행에서만 실제 동작 없이 스와이프 방향을 보여 준다.
  func showSwipeHint() {
    self.layoutIfNeeded()

    /// 읽기 방향에 맞춰 뒤쪽 동작을 드러낼 거리다.
    let offset = (self.swipeHint.bounds.width + 10)
      * (self.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1)

    self.swipeHint.layer.cornerRadius = 14
    self.swipeHint.clipsToBounds = true
    self.swipeHint.transform = CGAffineTransform(translationX: offset, y: 0)
    self.swipeHint.isHidden = false
    UIView.animate(withDuration: 0.32, animations: {
      self.bodyStack.transform = CGAffineTransform(translationX: -offset, y: 0)
      self.swipeHint.transform = .identity
    }, completion: { [weak self] finished in
      guard let self, finished, !self.swipeHint.isHidden else { return }

      self.hintTask = Task { [weak self] in
        // 대기 취소는 아래에서 작업 상태를 확인해 처리한다.
        try? await Task.sleep(for: .milliseconds(860))

        guard let self, !Task.isCancelled else { return }

        UIView.animate(withDuration: 0.32) {
          self.bodyStack.transform = .identity
          self.swipeHint.transform = CGAffineTransform(translationX: offset, y: 0)
        } completion: { [weak self] finished in
          if finished {
            self?.resetSwipeHint()
          }
        }
      }
    })
  }

  /// 안내 중 드러난 버튼을 직접 눌러도 같은 장소를 숨긴다.
  ///
  /// - Parameter sender: 첫 행의 관심 없음 버튼이다.
  @IBAction private func hideHintDidTap(_ sender: UIButton) {
    self.resetSwipeHint()
    self.onHidePlace?()
  }

  /// 재사용이나 직접 조작 시 안내를 즉시 종료한다.
  func resetSwipeHint() {
    guard !self.swipeHint.isHidden else { return }

    self.hintTask?.cancel()
    self.hintTask = nil
    self.bodyStack.layer.removeAllAnimations()
    self.swipeHint.layer.removeAllAnimations()
    self.bodyStack.transform = .identity
    self.swipeHint.transform = .identity
    self.swipeHint.isHidden = true
  }

  /// 결과 행의 저장 또는 취소를 요청한다.
  ///
  /// - Parameter sender: 사용자가 누른 즐겨찾기 버튼.
  @IBAction private func favoriteDidTap(_ sender: UIButton) {
    self.onFavorite?()
  }

  /// 지도에서 선택된 마커와 같은 장소임을 행 배경으로 구분한다.
  ///
  /// - Parameter isSelected: 지도에서 현재 선택된 장소인지 나타낸다.
  func setMarkerSelected(_ isSelected: Bool) {
    self.selectionHighlightView.isHidden = !isSelected
    self.accessibilityTraits = isSelected ? [.button, .selected] : .button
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
