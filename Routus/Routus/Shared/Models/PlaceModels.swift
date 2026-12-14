import Foundation

/// 위도·경도 순서의 좌표.
nonisolated struct Coordinate: Equatable, Hashable, Sendable {
  let latitude: Double
  let longitude: Double
}

/// 검색 기준 지역. 수동 지역 선택과 기준 위치 상태에 사용한다.
nonisolated struct SearchRegion: Equatable, Hashable, Sendable {
  let id: String
  let name: String
  let center: Coordinate
  /// 시·구 같은 보조 설명.
  let subtitle: String?

  init(id: String, name: String, center: Coordinate, subtitle: String? = nil) {
    self.id = id
    self.name = name
    self.center = center
    self.subtitle = subtitle
  }
}

nonisolated struct SearchFilters: Equatable, Hashable, Sendable {
  var maxDistanceMeters: Int?
  var maxBudgetKRWPerPerson: Int?

  init(maxDistanceMeters: Int? = nil, maxBudgetKRWPerPerson: Int? = nil) {
    self.maxDistanceMeters = maxDistanceMeters
    self.maxBudgetKRWPerPerson = maxBudgetKRWPerPerson
  }
}

nonisolated enum PlaceSearchMode: Equatable, Hashable, Sendable {
  case keyword
  case conditions
  case nearby
}

nonisolated enum PlaceSearchRequest: Equatable, Hashable, Sendable {
  case keyword(center: Coordinate, keyword: String, filters: SearchFilters)
  case conditions(center: Coordinate, keyword: String?, filters: SearchFilters)
  case nearby(center: Coordinate)

  var mode: PlaceSearchMode {
    switch self {
    case .keyword: return .keyword
    case .conditions: return .conditions
    case .nearby: return .nearby
    }
  }

  var center: Coordinate {
    switch self {
    case let .keyword(center, _, _): return center
    case let .conditions(center, _, _): return center
    case let .nearby(center): return center
    }
  }

  var keyword: String? {
    switch self {
    case let .keyword(_, keyword, _): return keyword
    case let .conditions(_, keyword, _): return keyword
    case .nearby: return nil
    }
  }

  /// 같은 검색어와 조건으로 기준점만 바꾼 요청을 만든다.
  func moving(to newCenter: Coordinate) -> PlaceSearchRequest {
    switch self {
    case let .keyword(_, keyword, filters):
      return .keyword(center: newCenter, keyword: keyword, filters: filters)
    case let .conditions(_, keyword, filters):
      return .conditions(center: newCenter, keyword: keyword, filters: filters)
    case .nearby:
      return .nearby(center: newCenter)
    }
  }
}

nonisolated struct PlaceDetails: Equatable, Hashable, Sendable {
  /// 도로명 주소가 있으면 도로명, 없으면 지번 주소.
  var address: String?
  var roadAddress: String?
  var lotAddress: String?
  var summary: String?
  var imageURL: URL?
  var rating: Double?
  var reviewCount: Int?
  var openingHoursText: String?
  var priceKRWPerPerson: Int?

  init(
    address: String? = nil,
    roadAddress: String? = nil,
    lotAddress: String? = nil,
    summary: String? = nil,
    imageURL: URL? = nil,
    rating: Double? = nil,
    reviewCount: Int? = nil,
    openingHoursText: String? = nil,
    priceKRWPerPerson: Int? = nil
  ) {
    self.address = address
    self.roadAddress = roadAddress
    self.lotAddress = lotAddress
    self.summary = summary
    self.imageURL = imageURL
    self.rating = rating
    self.reviewCount = reviewCount
    self.openingHoursText = openingHoursText
    self.priceKRWPerPerson = priceKRWPerPerson
  }
}

nonisolated struct Recommendation: Equatable, Hashable, Sendable {
  let activityName: String
  let reason: String
  let estimatedDurationSeconds: Int?
  let estimatedCostKRWPerPerson: Int?
}

/// 모드가 바뀌어도 같은 장소를 가리키는 안정적인 `id`를 가진 장소.
nonisolated struct Place: Equatable, Hashable, Sendable {
  let id: String
  let name: String
  let category: String
  let coordinate: Coordinate
  let distanceMeters: Int?
  let details: PlaceDetails?
  let recommendation: Recommendation?
}

nonisolated struct PlaceSearchResponse: Equatable, Sendable {
  let places: [Place]
}

nonisolated struct FavoritePlace: Equatable, Sendable {
  let place: Place
  let recommendation: Recommendation?
}

nonisolated struct WalkingRoute: Equatable, Sendable {
  let coordinates: [Coordinate]
  let distanceMeters: Int
  let expectedTravelTimeSeconds: Int
}
