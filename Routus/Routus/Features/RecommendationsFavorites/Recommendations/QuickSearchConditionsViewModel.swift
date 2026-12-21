import Foundation

/// 사용자가 입력한 추천 조건을 묶는다.
struct RecommendationCriteria: Equatable {
  /// 선택한 남은 시간 구간이다.
  var time: AvailableTime? = AvailableTime(minutes: 30)
  /// 실내 활동의 추천 순위를 높일지 나타낸다.
  var preferIndoor = false
  /// 선택한 1인 예산 구간이다.
  var budget: Budget?
  /// 사용자가 선택한 활동 종류다.
  var activities: Set<Activity> = []
  /// 검색 기준점에서 허용하는 최대 거리이며 단위는 미터다.
  var maxDistanceMeters: Int? = SearchFilters.defaultRadiusMeters

  /// 공통 장소 검색에 전달할 거리와 예산 상한이다.
  var filters: SearchFilters {
    SearchFilters(
      maxDistanceMeters: self.maxDistanceMeters,
      maxBudgetKRWPerPerson: self.budget?.maximum
    )
  }

  /// 선택한 남은 시간과 활동을 서버 요청 형식으로 바꾼다.
  var recommendationPreferences: RecommendationPreferences? {
    guard
      self.time != nil || !self.activities.isEmpty
    else {
      return nil
    }

    return RecommendationPreferences(
      availableTime: self.time?.serverCode,
      activityTypes: self.activities.isEmpty ? nil : self.activities.map(\.serverCode).sorted()
    )
  }

  /// 활동에 사용할 시간과 이전 서버의 구간을 구분한다.
  struct AvailableTime: Equatable {
    /// 사용자가 선택한 시간이며 단위는 분이다.
    let minutes: Int
    /// 이전 서버의 두 시간 이상 선택에만 시간 상한을 적용하지 않는다.
    var isOpenEnded = false

    /// 기존 요청으로 표현할 수 있는 시간만 변환한다.
    var serverCode: String? {
      switch self.minutes {
      case 30: return "30_minutes"
      case 60: return "one_hour"
      case 120 where self.isOpenEnded: return "two_hours_or_more"
      default: return nil
      }
    }

    /// 샘플 검색에 적용할 상한이며 단위는 초다.
    var maximumSeconds: Int? {
      self.isOpenEnded ? nil : self.minutes * 60
    }
  }

  /// 1인 비용이 상한 이하인 장소를 포함한다.
  struct Budget: Equatable {
    /// 기존 샘플 검색의 예산 하한은 무료 장소를 포함하도록 항상 0원이다.
    var minimum: Int { 0 }

    /// 사용자가 입력한 1인당 최대 비용이며 단위는 원이다.
    let maximum: Int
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
  private(set) var criteria: RecommendationCriteria
  /// 무료 전용 진입에서 비용 변경을 차단한다.
  let isBudgetLocked: Bool
  /// 분 단위와 실내 선호를 처리하는 검색 흐름에서만 사용한다.
  let supportsMinutePreferences: Bool
  /// 스토리보드 시간 선택 항목 순서이며 단위는 분이다.
  static let minutes = [15, 30, 45, 60, 120]
  /// 현재 검색에서 선택할 수 있는 시간을 화면 순서대로 제공한다.
  var visibleMinutes: [Int] {
    self.supportsMinutePreferences ? Self.minutes : [30, 60, 120]
  }

  /// 스토리보드 예산 상한 순서이며 단위는 원이다.
  static let budgets = [0, 3000, 5000, 10000, 30000]
  /// 현재 입력 화면에서 조건을 이미 제출했는지 나타낸다.
  private(set) var didSubmit = false

  /// 원래 조건을 변경하지 않고 편집할 사본을 준비한다.
  ///
  /// - Parameters:
  ///   - criteria: 새 검색 기본값 또는 이전에 제출한 조건이다.
  ///   - isBudgetLocked: 무료 장소만 찾는 경로인지 나타낸다.
  ///   - supportsMinutePreferences: 신규 조건을 전달받을 수 있는지 나타낸다.
  ///   - pendingActivity: 신규 진입에서 한 번만 전달받는 활동이다.
  init(
    criteria: RecommendationCriteria = RecommendationCriteria(),
    isBudgetLocked: Bool = false,
    supportsMinutePreferences: Bool = false,
    pendingActivity: RecommendationCriteria.Activity? = nil
  ) {
    self.criteria = criteria
    self.isBudgetLocked = isBudgetLocked
    self.supportsMinutePreferences = supportsMinutePreferences
    if isBudgetLocked {
      self.criteria.budget = .init(maximum: 0)
    }
    if let pendingActivity, criteria.activities.isEmpty {
      self.criteria.activities.insert(pendingActivity)
    }
  }

  /// 입력값을 적용할 수 있는지 검사한다.
  ///
  /// - Parameters:
  ///   - text: 시간(분) 또는 1인 비용(원)의 입력 문자열이다.
  ///   - isTime: 시간 입력 여부다.
  /// - Returns: 예산 공란 또는 유효한 정수인지 나타낸다.
  static func accepts(_ text: String, isTime: Bool) -> Bool {
    if text.isEmpty {
      return !isTime
    }
    guard
      text.utf8.allSatisfy({ (48...57).contains($0) }),
      let value = Int(text)
    else {
      return false
    }

    return !isTime || ((5...180).contains(value) && value.isMultiple(of: 5))
  }

  /// 남은 시간과 예산의 직접 입력 및 미리 정한 값을 동일하게 처리한다.
  ///
  /// - Parameters:
  ///   - text: 시간(분) 또는 비용(원)이며 예산 공란은 제한을 해제한다.
  ///   - isTime: 시간 변경 여부다.
  mutating func apply(_ text: String, isTime: Bool) {
    guard Self.accepts(text, isTime: isTime) else { return }

    if isTime, let minutes = Int(text) {
      self.criteria.time = .init(
        minutes: minutes,
        isOpenEnded: !self.supportsMinutePreferences && minutes == 120
      )
    } else if !self.isBudgetLocked {
      self.criteria.budget = Int(text).map { .init(maximum: $0) }
    }
  }

  /// 실내 선호를 순위 조건으로 반영한다.
  ///
  /// - Parameter preferred: 실내 활동을 선호하는지 나타낸다.
  mutating func setIndoorPreference(_ preferred: Bool) {
    self.criteria.preferIndoor = preferred
  }

  /// 이전 서버에 전달하면 의미가 사라지는 조건인지 나타낸다.
  var requiresNewContract: Bool {
    !self.supportsMinutePreferences
      && (self.criteria.preferIndoor || self.criteria.time?.serverCode == nil)
  }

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
    guard
      !self.didSubmit,
      !self.requiresNewContract
    else {
      return nil
    }

    self.didSubmit = true
    return self.criteria
  }
}
