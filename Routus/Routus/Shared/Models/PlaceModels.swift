import Foundation

/// 검색 기준 지역. 수동 지역 선택과 기준 위치 상태에 사용한다.
nonisolated struct SearchRegion: Equatable, Hashable, Sendable {
  /// 지역을 구분하는 ID.
  let id: String
  /// 지역 이름.
  let name: String
  /// 지역의 중심 좌표.
  let center: Coordinate
  /// 시·구 같은 보조 설명.
  let subtitle: String?

  /// 지역 정보를 담아 만든다.
  ///
  /// - Parameters:
  ///   - id: 지역을 구분하는 ID.
  ///   - name: 지역 이름.
  ///   - center: 지역의 중심 좌표.
  ///   - subtitle: 시·구 같은 보조 설명. 없으면 nil이다.
  init(id: String, name: String, center: Coordinate, subtitle: String? = nil) {
    self.id = id
    self.name = name
    self.center = center
    self.subtitle = subtitle
  }
}

/// 즐겨찾기에 저장한 장소와 추천 활동.
nonisolated struct FavoritePlace: Equatable, Sendable {
  /// 즐겨찾기에 저장한 장소.
  let place: Place
  /// 함께 저장한 추천 활동. 없으면 nil이다.
  let recommendation: Recommendation?
}

/// 도보 경로의 좌표, 거리, 예상 소요 시간.
nonisolated struct WalkingRoute: Equatable, Sendable {
  /// 경로선을 이루는 좌표 목록.
  let coordinates: [Coordinate]
  /// 경로 길이(미터).
  let distanceMeters: Int
  /// 예상 도보 이동 시간(초).
  let expectedTravelTimeSeconds: Int
}

// MARK: - PlaceSearchRequest 보조

/// 검색 요청의 모드, 기준점, 검색어를 꺼내고 기준점을 바꾼다.
extension PlaceSearchRequest {
  /// 요청의 검색 모드.
  var mode: PlaceSearchMode {
    switch self {
    case .keyword: return .keyword
    case .conditions: return .conditions
    case .nearby: return .nearby
    }
  }

  /// 요청의 검색 기준 좌표.
  var center: Coordinate {
    switch self {
    case let .keyword(center, _, _): return center
    case let .conditions(center, _, _): return center
    case let .nearby(center): return center
    }
  }

  /// 요청의 검색어. 가까운 곳 요청에는 없다.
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
