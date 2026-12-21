import Foundation

/// 추천 상세에 표시하는 비용과 일정, 절약 대안의 경계 조건을 확인한다.
extension FavoritesChecks {
  /// 가격과 식별자가 다른 추천 장소를 만든다.
  ///
  /// - Parameters:
  ///   - id: 서버 순서를 구분할 장소 ID다.
  ///   - cost: 1인 비용이며 단위는 원이다.
  /// - Returns: 추천 이유가 없는 조건 기반 활동이다.
  private static func candidate(_ id: String, cost: Int?) -> Place {
    Place(
      id: id,
      name: id,
      category: "카페",
      coordinate: SamplePlaceSearchService.center,
      distanceMeters: 120,
      details: nil,
      recommendation: Recommendation(
        activityName: "책 읽기",
        reason: " ",
        estimatedDurationSeconds: 1201,
        estimatedCostKRWPerPerson: cost
      )
    )
  }

  /// 미확인 금액, 동점의 서버 순서, 만료, 올림과 내림을 검사한다.
  ///
  /// - Parameter store: 테스트 전용 즐겨찾기 저장소다.
  static func checkRecommendationDetail(store: FavoritesEditingStore) {
    /// 서버에서 받은 추천 장소다.
    let place = self.candidate("selected", cost: 4500)
    /// 서울 오전 9시를 기준으로 시간을 비교한다.
    let now = Date(timeIntervalSince1970: 0)

    /// 25분 1초가 걸리고 여유가 59초 남은 일정이다.
    let schedule = ActivityExecution.Schedule(
      origin: place.coordinate,
      isEstimated: false,
      departureAt: now,
      walkingSeconds: 300,
      activitySeconds: 1201,
      earliestArrivalAt: nil,
      latestArrivalAt: now.addingTimeInterval(359),
      endAt: now.addingTimeInterval(1501),
      deadline: now.addingTimeInterval(1560)
    )

    /// 동일 장소, 만료, 미확인, 동가와 더 저렴한 후보를 섞은 입력이다.
    let context = RecommendationDetailViewModel.Context(
      candidates: [
        self.candidate("selected", cost: 0),
        self.candidate("expired", cost: 0),
        self.candidate("unknown", cost: nil),
        self.candidate("equal", cost: 4500),
        self.candidate("first", cost: 2000),
        self.candidate("second", cost: 2000)
      ],
      budget: 5000,
      hoursVerified: false
    ) { candidate, date in
      candidate.id != "expired" && date <= now.addingTimeInterval(59) ? schedule : nil
    }

    /// 공통 응답 확장 이전과 이후의 화면 상태를 비교한다.
    var model = RecommendationDetailViewModel(place: place, store: store)
    precondition(model.reason.isEmpty && model.title == "책 읽기")
    precondition(model.duration(for: nil) == "현장 약 21분")
    precondition(model.alternative(at: now) == nil)
    model.context = context
    precondition(model.cost == "4,500원" && model.balance == "남은 예산 500원")
    precondition(model.duration(for: schedule) == "약 26분")
    /// 합계와 구간별 올림, 마감 전 여유의 내림을 구분한다.
    let timeline = model.timeline(for: schedule)
    precondition(timeline.breakdown == "도보 5분 · 활동 21분")
    precondition(timeline.departure == "09:00" && timeline.arrival == "09:05")
    precondition(timeline.end == "09:25" && timeline.margin == "여유 1분 미만")
    precondition(model.alternative(at: now)?.place.id == "first")
    precondition(model.alternative(at: now)?.savings == 2500)
    precondition(model.alternative(at: now.addingTimeInterval(60)) == nil)

    /// 가격이 없는 장소는 무료로 간주하거나 비교하지 않는다.
    let unknown = RecommendationDetailViewModel(
      place: self.candidate("unknown", cost: nil),
      store: store,
      context: context
    )

    precondition(unknown.cost == "가격 미확인" && unknown.alternative(at: now) == nil)
    /// 0원이 확인된 장소는 무료로 표시한다.
    let free = RecommendationDetailViewModel(place: self.candidate("free", cost: 0), store: store)
    precondition(free.cost == "무료")
    print("추천 상세 일정·비용·이유 누락·최저가 동점·만료 검사 통과")
  }
}
