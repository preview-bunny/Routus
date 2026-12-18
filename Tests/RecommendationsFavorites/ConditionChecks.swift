import Foundation

/// 서버 요청과 독립적으로 입력 검증과 샘플 순위를 확인한다.
extension FavoritesChecks {
  /// 기본값과 직접 입력, 편집 취소, 무료 고정과 선호 순위를 검사한다.
  ///
  /// - Throws: 샘플 검색이 취소되면 전달한다.
  static func checkConditions() async throws {
    /// 직접 입력 검증과 화면 상태를 관리하는 타입이다.
    typealias Model = QuickSearchConditionsViewModel
    /// 현재 서버로 요청하는 화면이다.
    var legacy = Model()
    precondition(legacy.criteria.filters.maxDistanceMeters == 500)
    precondition(legacy.criteria.budget == nil && !legacy.criteria.preferIndoor)
    precondition(legacy.criteria.recommendationPreferences?.availableTime == "30_minutes")
    legacy.apply("45", isTime: true)
    precondition(legacy.submit() == nil)
    legacy.apply("120", isTime: true)
    precondition(legacy.submit()?.recommendationPreferences?.availableTime == "two_hours_or_more")
    precondition(!Model.accepts("", isTime: true))
    for text in ["0", "4", "6", "181", "185", "3.5"] {
      precondition(!Model.accepts(text, isTime: true))
    }
    for text in ["5", "35", "180"] {
      precondition(Model.accepts(text, isTime: true))
    }
    for text in ["-1", "12.5", "금액", String(repeating: "9", count: 30)] {
      precondition(!Model.accepts(text, isTime: false))
    }
    /// 새 명세를 사용하는 샘플 화면이다.
    var model = Model(supportsMinutePreferences: true, pendingActivity: .walk)
    model.apply("0", isTime: false)
    precondition(model.criteria.filters.maxBudgetKRWPerPerson == 0)
    model.apply("", isTime: false)
    precondition(model.criteria.budget == nil)
    model.apply("120", isTime: true)
    precondition(model.criteria.time?.maximumSeconds == 7200)
    model.apply("35", isTime: true)
    model.apply("8250", isTime: false)
    /// 편집 취소 후 원래 적용값을 비교할 사본이다.
    let original = model.criteria
    /// 무료 고정에서 다른 예산으로 변경할 수 없다.
    var locked = Model(criteria: original, isBudgetLocked: true, pendingActivity: .food)
    locked.apply("3300", isTime: false)
    precondition(locked.criteria.budget?.maximum == 0)
    precondition(locked.criteria.activities == [.walk])
    precondition(original.budget?.maximum == 8250)
    /// 같은 장소 후보를 대상으로 순위만 바뀌는지 확인한다.
    let request = PlaceSearchRequest.conditions(
      center: SamplePlaceSearchService.center,
      keyword: nil,
      filters: original.filters
    )
    /// 산책을 선호한 순서다.
    let outdoor = try await SamplePlaceSearchService(criteria: original).search(request)
    precondition(outdoor.places.first?.category == "산책")
    model.toggleActivity(.walk)
    model.setIndoorPreference(true)
    /// 실내 활동을 선호한 순서다.
    let indoor = try await SamplePlaceSearchService(criteria: model.criteria).search(request)
    precondition(indoor.places.first?.category != "산책")
    precondition(Set(indoor.places.map(\.id)) == Set(outdoor.places.map(\.id)))
    precondition(indoor.places.allSatisfy {
      ($0.details?.priceKRWPerPerson ?? Int.max) <= 8250
        && ($0.recommendation?.estimatedDurationSeconds ?? Int.max) <= 2100
    })
    precondition(model.submit()?.preferIndoor == true)
    precondition(model.submit() == nil)
    print("추천 조건·무료 고정·샘플 순위·중복 제출 검사 통과")
  }
}
