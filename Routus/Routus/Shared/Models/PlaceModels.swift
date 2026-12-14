import Foundation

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

nonisolated struct FavoritePlace: Equatable, Sendable {
  let place: Place
  let recommendation: Recommendation?
}

nonisolated struct WalkingRoute: Equatable, Sendable {
  let coordinates: [Coordinate]
  let distanceMeters: Int
  let expectedTravelTimeSeconds: Int
}

// MARK: - PlaceSearchRequest 보조

extension PlaceSearchRequest {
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
