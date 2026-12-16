import Foundation

/// 사용자가 입력한 추천 조건을 묶는다.
struct RecommendationCriteria: Equatable {
  /// 선택한 남은 시간 구간이다.
  var time: AvailableTime?
  /// 선택한 1인 예산 구간이다.
  var budget: Budget?
  /// 사용자가 선택한 활동 종류다.
  var activities: Set<Activity> = []
  /// 검색 기준점에서 허용하는 최대 거리이며 단위는 미터다.
  var maxDistanceMeters: Int?

  /// 공통 장소 검색에 전달할 거리와 예산 상한이다.
  var filters: SearchFilters {
    SearchFilters(
      maxDistanceMeters: self.maxDistanceMeters,
      maxBudgetKRWPerPerson: self.budget?.maximum
    )
  }

  /// 선택한 남은 시간과 활동을 서버 요청 형식으로 바꾼다.
  var recommendationPreferences: RecommendationPreferences? {
    guard self.time != nil || !self.activities.isEmpty else { return nil }
    return RecommendationPreferences(
      availableTime: self.time?.serverCode,
      activityTypes: self.activities.isEmpty ? nil : self.activities.map(\.serverCode).sorted()
    )
  }

  /// 추천 활동에 사용할 수 있는 시간 구간을 나타낸다.
  enum AvailableTime: Int, CaseIterable {
    /// 사용 가능한 시간이 30분인 조건이다.
    case thirtyMinutes
    /// 사용 가능한 시간이 한 시간인 조건이다.
    case oneHour
    /// 시간 상한을 적용하지 않는 두 시간 이상 조건이다.
    case twoHoursOrMore

    /// 서버에 전달하는 남은 시간 코드다.
    var serverCode: String {
      switch self {
      case .thirtyMinutes: return "30_minutes"
      case .oneHour: return "one_hour"
      case .twoHoursOrMore: return "two_hours_or_more"
      }
    }

    /// 활동에 허용하는 최대 시간이며 단위는 초다.
    var maximumSeconds: Int? {
      switch self {
      case .thirtyMinutes: return 30 * 60
      case .oneHour: return 60 * 60
      case .twoHoursOrMore: return nil
      }
    }
  }

  /// 추천 장소의 1인 예산 구간이다.
  enum Budget: Int, CaseIterable {
    /// 1만 원 이하인 예산 구간이다.
    case underTenThousand
    /// 1만 원 초과 3만 원 이하인 예산 구간이다.
    case tenToThirtyThousand
    /// 3만 원을 초과하는 예산 구간이다.
    case thirtyThousandOrMore

    /// 선택한 예산 구간의 최솟값이며 단위는 원이다.
    var minimum: Int {
      switch self {
      case .underTenThousand: return 0
      case .tenToThirtyThousand: return 10_001
      case .thirtyThousandOrMore: return 30_001
      }
    }

    /// 선택한 예산 구간의 최댓값이며 단위는 원이다.
    var maximum: Int? {
      switch self {
      case .underTenThousand: return 10_000
      case .tenToThirtyThousand: return 30_000
      case .thirtyThousandOrMore: return nil
      }
    }
  }

  /// 추천 조건에서 선택할 수 있는 활동 종류다.
  enum Activity: Int, CaseIterable {
    /// 휴식 활동을 나타낸다.
    case rest
    /// 데이트 활동을 나타낸다.
    case date
    /// 혼자 즐기는 활동을 나타낸다.
    case solo
    /// 문화 활동을 나타낸다.
    case culture
    /// 산책 활동을 나타낸다.
    case walk
    /// 먹거리 활동을 나타낸다.
    case food

    /// 서버에 전달하는 활동 종류 코드다.
    var serverCode: String {
      switch self {
      case .rest: return "rest"
      case .date: return "date"
      case .solo: return "solo"
      case .culture: return "culture"
      case .walk: return "walk"
      case .food: return "food"
      }
    }
  }
}

/// 조건 입력 화면의 활동 선택과 제출 상태를 관리한다.
struct QuickSearchConditionsViewModel {
  /// 제출할 추천 조건이다.
  var criteria = RecommendationCriteria()
  /// 현재 입력 화면에서 조건을 이미 제출했는지 나타낸다.
  private(set) var didSubmit = false

  /// 입력 조건에서 활동을 선택하거나 해제한다.
  ///
  /// - Parameter activity: 선택 상태를 전환할 활동.
  mutating func toggleActivity(_ activity: RecommendationCriteria.Activity) {
    if self.criteria.activities.remove(activity) == nil {
      self.criteria.activities.insert(activity)
    }
  }

  /// 현재 조건을 한 번만 제출할 수 있게 한다.
  ///
  /// - Returns: 처음 제출한 조건. 이미 제출했다면 nil.
  mutating func submit() -> RecommendationCriteria? {
    guard !self.didSubmit else { return nil }
    self.didSubmit = true
    return self.criteria
  }
}
