import Foundation

struct RecommendationCriteria: Equatable {
  var time: AvailableTime?
  var budget: Budget?
  var activities: Set<Activity> = []
  var maxDistanceMeters: Int?

  var filters: SearchFilters {
    SearchFilters(
      maxDistanceMeters: self.maxDistanceMeters,
      maxBudgetKRWPerPerson: self.budget?.maximum
    )
  }

  enum AvailableTime: Int, CaseIterable {
    case thirtyMinutes
    case oneHour
    case twoHoursOrMore

    var maximumSeconds: Int? {
      switch self {
      case .thirtyMinutes: return 30 * 60
      case .oneHour: return 60 * 60
      case .twoHoursOrMore: return nil
      }
    }
  }

  enum Budget: Int, CaseIterable {
    case underTenThousand
    case tenToThirtyThousand
    case thirtyThousandOrMore

    var minimum: Int {
      switch self {
      case .underTenThousand: return 0
      case .tenToThirtyThousand: return 10_001
      case .thirtyThousandOrMore: return 30_001
      }
    }

    var maximum: Int? {
      switch self {
      case .underTenThousand: return 10_000
      case .tenToThirtyThousand: return 30_000
      case .thirtyThousandOrMore: return nil
      }
    }
  }

  enum Activity: Int, CaseIterable {
    case rest
    case date
    case solo
    case culture
    case walk
    case food
  }
}

struct QuickSearchConditionsViewModel {
  var criteria = RecommendationCriteria()
  private(set) var didSubmit = false

  mutating func toggleActivity(_ activity: RecommendationCriteria.Activity) {
    if self.criteria.activities.remove(activity) == nil {
      self.criteria.activities.insert(activity)
    }
  }

  mutating func submit() -> RecommendationCriteria? {
    guard !self.didSubmit else { return nil }
    self.didSubmit = true
    return self.criteria
  }
}
