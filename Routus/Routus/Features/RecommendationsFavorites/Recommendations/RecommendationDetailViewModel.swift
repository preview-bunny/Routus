import Foundation

/// 추천 상세의 표시 문구와 즐겨찾기 동작을 제공한다.
@MainActor
struct RecommendationDetailViewModel {
  /// 추천 상세의 대상 장소다.
  let place: Place
  /// 현재 장소의 저장 상태를 조회하고 변경하는 저장소다.
  let store: FavoritesEditingStore

  /// 이 상세에 예시 추천을 표시하는지 나타낸다.
  var showsExample: Bool { self.place.recommendation == nil }
  /// 실제 응답을 우선하고 수신 전에는 화면에 예시만 표시한다.
  private var displayRecommendation: Recommendation {
    self.place.recommendation ?? SamplePlaceSearchService.exampleRecommendation(
      for: self.place.category
    )
  }

  /// 추천 활동명으로 표시할 제목이다.
  var title: String { self.displayRecommendation.activityName }
  /// AI 이유가 없으면 빈 문자열로 이유 카드를 숨긴다.
  var reason: String { self.displayRecommendation.reason ?? "" }

  /// 예상 소요 시간을 분 단위로 표시한 문구다.
  var duration: String? {
    self.displayRecommendation.durationText
  }

  /// 예상 비용을 원 단위로 표시한 1인 비용 문구다.
  var cost: String? {
    self.displayRecommendation.costText
  }

  /// 현재 장소가 저장되었는지 식별자로 조회한다.
  ///
  /// - Returns: 현재 장소가 저장돼 있으면 참.
  /// - Throws: 저장소에서 즐겨찾기를 조회하지 못하면 발생한다.
  func isSaved() throws -> Bool {
    try self.store.isFavorite(self.place)
  }

  /// 현재 장소의 저장 상태를 전환한다.
  ///
  /// - Returns: 변경 후 즐겨찾기에 저장되어 있으면 참.
  /// - Throws: 기존 상태를 조회하거나 저장 또는 삭제하지 못하면 발생한다.
  func toggleFavorite() throws -> Bool {
    try self.store.toggleFavorite(self.place)
  }
}

/// 추천 목록과 상세에 적용할 예상 시간 및 비용의 표시 형식을 제공한다.
extension Recommendation {
  /// 예상 소요 시간을 분 단위로 올림해 표시한다.
  var durationText: String? {
    /// 서버에서 받은 예상 소요 시간이며 단위는 초다.
    guard let seconds = self.estimatedDurationSeconds else { return nil }
    return "약 \(Int((Double(seconds) / 60).rounded(.up)))분"
  }

  /// 원 단위 1인 비용을 표시한다.
  var costText: String? {
    /// 서버에서 받은 1인 예상 비용이며 단위는 원이다.
    guard let cost = self.estimatedCostKRWPerPerson else { return nil }
    return "1인 \(cost.formatted())원"
  }
}
