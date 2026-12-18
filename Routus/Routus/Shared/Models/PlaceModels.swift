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

  /// 검색 결과가 지역 이름으로 입력한 검색어와 일치하는지 확인한다.
  ///
  /// - Parameter keyword: 장소 검색 화면에 입력한 검색어다.
  /// - Returns: 이름, 전체 주소 또는 행정구역·역 접미사를 생략한 이름과 일치하면 true다.
  func matchesSearchKeyword(_ keyword: String) -> Bool {
    /// 공백을 제외한 검색어다.
    let query = keyword.filter { !$0.isWhitespace }
    guard !query.isEmpty else { return false }

    /// 호선 정보가 붙은 역 이름에서 첫 단어다.
    let firstWord = self.name.split(separator: " ").first
    /// 호선 정보를 제외한 역 이름 또는 원래 지역 이름이다.
    let shortName = if let firstWord, firstWord.hasSuffix("역") {
      String(firstWord)
    } else {
      self.name
    }
    /// 지역 이름 앞에 시·구 정보를 붙인 주소다.
    let address = [self.subtitle, self.name].compactMap { $0 }.joined()
    /// 검색어와 비교할 지역 이름 및 주소다.
    let names = [self.name, shortName, address]

    return names.contains { name in
      /// 공백을 제외한 지역 이름이다.
      let normalized = name.filter { !$0.isWhitespace }
      guard normalized != query else { return true }
      guard normalized.hasPrefix(query) else { return false }

      /// 검색어 뒤에 붙은 행정구역 또는 역 표시다.
      let suffix = normalized.dropFirst(query.count)
      return suffix.range(
        of: #"^(역|[0-9]*동([0-9]+가)?|읍|면|리|구|군|시|도)$"#,
        options: .regularExpression
      ) != nil
    }
  }
}

/// 즐겨찾기에 저장한 장소와 추천 활동.
nonisolated struct FavoritePlace: Equatable, Sendable {
  /// 즐겨찾기에 저장한 장소.
  let place: Place
  /// 함께 저장한 추천 활동. 없으면 nil이다.
  let recommendation: Recommendation?
}

/// 자동차 경로 상세에 표시할 요금과 운전 안내다.
nonisolated struct DrivingDetails: Equatable, Sendable {
  /// 통행료(원)다. 누락된 요금과 무료 구간을 구분한다.
  let toll: Int?
  /// 일반 택시 예상 요금(원)이다.
  let taxi: Int?
  /// 도로 순서대로 받은 운전 안내다.
  let guides: [Guide]

  /// 직전 지점부터의 거리와 해당 지점의 안내다.
  struct Guide: Equatable, Sendable, Decodable {
    /// 직전 안내 이후 이동 거리(미터)다.
    let distance: Int
    /// 제공자가 반환한 회전 또는 진입 안내다.
    let guidance: String
  }
}

/// 대중교통 후보 한 개에 포함된 환승, 요금과 이동 단계다.
nonisolated struct TransitDetails: Equatable, Sendable {
  /// 대중교통 환승 횟수다.
  let transfers: Int
  /// 노선별 요금 범위(원)다. 단일 요금은 양 끝이 같다.
  let fare: ClosedRange<Int>?
  /// 출발부터 도착까지의 단계 목록이다.
  let steps: [Step]

  /// 버스, 지하철 또는 도보로 이동하는 한 구간이다.
  struct Step: Equatable, Sendable {
    /// 이동 수단이다.
    let kind: Kind
    /// 승하차나 환승을 설명하는 원문이다.
    let guidance: String
    /// 구간 거리(미터)다.
    let distance: Int
    /// 구간 시간(초)이다.
    let time: Int
    /// 경유 정류장 또는 역 이름이다.
    let stops: [String]
    /// 이용할 수 있는 노선명이다.
    let vehicles: [String]
  }

  /// 대중교통 응답의 이동 수단 코드다.
  enum Kind: String, Sendable {
    /// 버스 탑승이다.
    case bus = "BUS"
    /// 지하철 탑승이다.
    case subway = "SUBWAY"
    /// 도보 이동이다.
    case walking = "WALKING"
  }
}

/// 이동 경로의 좌표, 거리, 예상 소요 시간이다.
nonisolated struct WalkingRoute: Equatable, Sendable {
  /// 경로선을 이루는 좌표 목록.
  let coordinates: [Coordinate]
  /// 경로 길이(미터).
  let distanceMeters: Int
  /// 예상 이동 시간(초)이다.
  let expectedTravelTimeSeconds: Int
  /// 중복 좌표를 제거한 경로의 시작점 인덱스별 도보 안내 문구다.
  var guidanceByIndex: [Int: String] = [:]
  /// 자동차 경로에만 포함되는 추가 정보다.
  var driving: DrivingDetails? = nil
  /// 대중교통 경로에서만 제공되는 노선과 요금 정보다.
  var transit: TransitDetails? = nil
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
    case let .conditions(center, _, _, _): return center
    case let .nearby(center): return center
    }
  }

  /// 요청의 검색어. 가까운 곳 요청에는 없다.
  var keyword: String? {
    switch self {
    case let .keyword(_, keyword, _): return keyword
    case let .conditions(_, keyword, _, _): return keyword
    case .nearby: return nil
    }
  }

  /// 같은 검색어와 조건으로 기준점만 바꾼 요청을 만든다.
  ///
  /// - Parameter newCenter: 새 검색 기준 좌표.
  /// - Returns: 검색 기준 좌표를 바꾼 요청.
  func moving(to newCenter: Coordinate) -> PlaceSearchRequest {
    switch self {
    case let .keyword(_, keyword, filters):
      return .keyword(center: newCenter, keyword: keyword, filters: filters)
    case let .conditions(_, keyword, filters, preferences):
      return .conditions(
        center: newCenter, keyword: keyword, filters: filters, preferences: preferences
      )
    case .nearby:
      return .nearby(center: newCenter)
    }
  }
}
