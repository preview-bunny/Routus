import Foundation

/// 추천 상세의 표시 문구와 즐겨찾기 동작을 제공한다.
@MainActor
struct RecommendationDetailViewModel {
  /// 추천 상세의 대상 장소다.
  let place: Place
  /// 현재 장소의 저장 상태를 조회하고 변경하는 저장소다.
  let store: FavoritesEditingStore

  /// 현재 탐색의 전체 후보와 일정 판정에 필요한 입력이다.
  var context: Context?
  /// 저장 장소 추천에서는 표시와 해제 모두 장소 식별자만 비교한다.
  var isSavedPlaceSearch = false

  /// 설명 상태와 재시도를 제공한다. 일반 상세와 이전 검색 응답에서는 nil이다.
  var explanation: RecommendationDetailBinding? { self.context?.explanation }

  /// 지도에서 전달한 순서와 시간 담당 서비스의 판정 결과를 사용한다.
  struct Context {
    /// 아직 목록에 펼치지 않은 장소를 포함하는 서버 순서의 후보들이다.
    let candidates: [Place]
    /// 1인 지출 상한이며 단위는 원이고 제한이 없으면 nil이다.
    let budget: Int?
    /// 해당 장소의 영업 여부를 일정과 대조했는지 나타낸다.
    let hoursVerified: Bool
    /// 샘플 전용 화면에서 가정한 도보 시간을 안내한다.
    var previewNote: String? = nil
    /// 같은 검색에서 선택한 활동 하나의 설명만 표시한다.
    var explanation: RecommendationDetailBinding? = nil
    /// 장소와 출발 시각을 받아 현재 유효한 일정만 반환한다.
    let schedule: (Place, Date) -> ActivityExecution.Schedule?
  }

  /// 화면에 표시할 활동명이며 이전 응답에 없으면 빈칸으로 둔다.
  var title: String { self.place.recommendation?.activityName ?? "" }

  /// 조건 기반 추천에서는 이유를 생략한다.
  var reason: String {
    self.place.recommendation?.reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }

  /// 1인 비용을 무료와 미확인으로 구분한다.
  var cost: String {
    Self.cost(for: self.place)
  }

  /// 추천 활동과 절약 대안에 공통으로 쓸 1인 비용 문구를 만든다.
  ///
  /// - Parameter place: 예상 비용을 확인할 장소다.
  /// - Returns: 무료, 원 단위 예상 비용 또는 가격 미확인 안내다.
  static func cost(for place: Place) -> String {
    guard
      let price = place.recommendation?.estimatedCostKRWPerPerson,
      price >= 0
    else {
      return "가격 미확인"
    }

    return price == 0 ? "무료" : "\(price.formatted())원"
  }

  /// 비용과 상한이 모두 있을 때만 잔액이나 초과액을 표시한다.
  var balance: String? {
    guard
      let price = self.place.recommendation?.estimatedCostKRWPerPerson,
      price >= 0,
      let budget = self.context?.budget
    else {
      return nil
    }

    if price > budget {
      return "예산 \((price - budget).formatted())원 초과"
    }
    return "남은 예산 \((budget - price).formatted())원"
  }

  /// 편도와 현장 시간을 합한 뒤 한 번만 분 단위로 올린다.
  ///
  /// - Parameter schedule: 현재 시각에 이용 가능한 일정이다.
  /// - Returns: 예상 시간 내역 또는 기존 응답의 현장 시간이다.
  func duration(for schedule: ActivityExecution.Schedule?) -> String? {
    guard
      let schedule
    else {
      return self.place.recommendation?.durationText.map { "현장 " + $0 }
    }

    /// 편도 도보와 현장 활동의 합계이며 단위는 초다.
    let total = schedule.walkingSeconds + schedule.activitySeconds
    return "약 \(Int(ceil(Double(total) / 60)))분"
  }

  /// 상세 화면에서 각 시각과 소요 내역을 별도 항목으로 표시한다.
  struct Timeline {
    /// 이동과 현장에 필요한 시간을 구분한 문구다.
    let breakdown: String
    /// 예상 출발 시각이다.
    let departure: String
    /// 예상 도착 시각이다.
    let arrival: String
    /// 활동 종료 예정 시각이다.
    let end: String
    /// 마감까지 남은 온전한 분을 안내한다.
    let margin: String
  }

  /// 서울 시각 기준으로 예상 일정과 여유를 계산한다.
  ///
  /// - Parameter schedule: 시간 검증을 통과한 일정이다.
  /// - Returns: 소요 내역과 세 시각 및 여유 문구다.
  func timeline(for schedule: ActivityExecution.Schedule) -> Timeline {
    /// 표시할 편도 도보 시간이며 단위는 분이다.
    let walk = Int(ceil(Double(schedule.walkingSeconds) / 60))
    /// 표시할 현장 활동 시간이며 단위는 분이다.
    let stay = Int(ceil(Double(schedule.activitySeconds) / 60))
    /// 서울 현지의 시각을 표시하는 형식이다.
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "ko_KR")
    clock.timeZone = TimeZone(identifier: "Asia/Seoul")
    clock.dateFormat = "HH:mm"
    /// 편도 도보를 마치는 시각이다.
    let arrival = schedule.departureAt.addingTimeInterval(Double(schedule.walkingSeconds))
    /// 마감까지 남은 여유 시간이며 단위는 분이다.
    let spare = Int(schedule.deadline.timeIntervalSince(schedule.endAt) / 60)
    return Timeline(
      breakdown: "도보 \(walk)분 · 활동 \(stay)분",
      departure: clock.string(from: schedule.departureAt),
      arrival: clock.string(from: arrival),
      end: clock.string(from: schedule.endAt),
      margin: spare > 0 ? "\(spare)분 여유" : "여유 1분 미만"
    )
  }

  /// 더 저렴한 유효 후보 중 첫 번째 최저가를 선택한다.
  ///
  /// - Parameter date: 후보의 유효성을 다시 확인할 시각이다.
  /// - Returns: 대안 장소와 절약 금액(원)이며 비교할 수 없으면 nil이다.
  func alternative(at date: Date) -> (place: Place, savings: Int)? {
    guard
      let context = self.context,
      let price = self.place.recommendation?.estimatedCostKRWPerPerson,
      price > 0
    else {
      return nil
    }

    /// 같은 가격이면 먼저 나온 장소를 유지한다.
    var best: Place?
    /// 현재 비교할 금액이며 단위는 원이다.
    var lowest = price
    for candidate in context.candidates {
      guard
        candidate.id != self.place.id,
        let cost = candidate.recommendation?.estimatedCostKRWPerPerson,
        cost >= 0,
        cost < lowest,
        cost <= (context.budget ?? Int.max),
        context.schedule(candidate, date) != nil
      else {
        continue
      }

      best = candidate
      lowest = cost
    }
    return best.map { ($0, price - lowest) }
  }

  /// 현재 장소가 저장되었는지 식별자로 조회한다.
  ///
  /// - Returns: 현재 장소가 저장돼 있으면 참.
  /// - Throws: 저장소에서 즐겨찾기를 조회하지 못하면 발생한다.
  func isSaved() throws -> Bool {
    try self.store.isFavorite(self.place, placeOnly: self.isSavedPlaceSearch)
  }

  /// 현재 장소의 저장 상태를 전환한다.
  ///
  /// - Returns: 변경 후 즐겨찾기에 저장되어 있으면 참.
  /// - Throws: 기존 상태를 조회하거나 저장 또는 삭제하지 못하면 발생한다.
  func toggleFavorite() throws -> Bool {
    try self.store.toggleFavorite(self.place, placeOnly: self.isSavedPlaceSearch)
  }
}

/// 추천 목록과 상세에 적용할 예상 시간 및 비용의 표시 형식을 제공한다.
extension Recommendation {
  /// 예상 소요 시간을 분 단위로 올림해 표시한다.
  var durationText: String? {
    /// 서버에서 받은 예상 소요 시간이며 단위는 초다.
    guard
      let seconds = self.estimatedDurationSeconds
    else {
      return nil
    }

    return "약 \(Int((Double(seconds) / 60).rounded(.up)))분"
  }

  /// 원 단위 1인 비용을 표시한다.
  var costText: String? {
    /// 서버에서 받은 1인 예상 비용이며 단위는 원이다.
    guard
      let cost = self.estimatedCostKRWPerPerson
    else {
      return nil
    }

    return "1인 \(cost.formatted())원"
  }
}

/// 검색 결과에 남아 있는 후보의 이름만 사용해 설명을 구성한다.
extension RecommendationDetailViewModel {
  /// 서버가 검증한 단계 순서와 분 단위 시간을 유지하는 표시 문구다.
  struct ExplanationText {
    /// 활동 순서와 각 단계별 소요 시간이다.
    let steps: [RecommendationDetail.Step]
    /// 동의와 응답 검증을 거친 취향 설명이다.
    let taste: String
    /// 현재 선택한 장소의 장단점을 후보별로 구분한 문구다.
    let comparisons: [(name: String, item: RecommendationDetail.Comparison)]
    /// 줄바꿈할 수 있도록 띄어 쓴 핵심 단어다.
    let keywords: [String]
  }

  /// 시간이나 추천 순위를 변경하지 않고 상세 설명을 화면용으로 변환한다.
  ///
  /// - Parameter detail: 세션에서 숨김과 만료를 반영한 상세 응답이다.
  /// - Returns: 화면에 표시할 순서와 후보 이름을 담은 설명이다.
  func explanationText(for detail: RecommendationDetail) -> ExplanationText {
    /// 이름이 확인되는 비교만 서버 순서대로 최대 두 곳까지 표시한다.
    let comparisons = detail.comparisons.compactMap { item
      -> (String, RecommendationDetail.Comparison)? in
      guard
        let candidate = self.context?.candidates.first(where: { $0.id == item.placeID }),
        candidate.id != self.place.id
      else {
        return nil
      }

      /// 화면에 표시할 비교 대상의 이름이다.
      let name = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard
        !name.isEmpty
      else {
        return nil
      }

      return (name, item)
    }

    return ExplanationText(
      steps: detail.steps,
      taste: detail.personalization?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
      comparisons: Array(comparisons.prefix(2)),
      keywords: detail.keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }.map { "#\($0)" }
    )
  }
}
