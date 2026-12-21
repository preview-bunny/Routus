import Foundation

/// 기기에만 남기는 동의 설정과 관심 없음 기록이다.
struct ActivityPreferences: Codable {
  /// 같은 장소와 활동에 반복 감점하지 않기 위한 최소 정보다.
  private struct Dismissal: Codable {
    /// 숨긴 장소 식별자다.
    let placeID: String
    /// 같은 장소 안에서 구분할 활동 식별자다.
    let activityID: String
    /// 감점할 활동 유형이다.
    let type: String
    /// 처음 숨긴 시각이다.
    let date: Date
  }

  /// 사용자가 명시적으로 동의해야 켜진다.
  var enabled = false
  /// 이 시각까지 저장한 즐겨찾기는 계산에서 뺀다.
  let clearedAt: Date?
  /// 최근에 숨긴 활동 목록이다.
  private var dismissals: [Dismissal] = []
  /// 90일을 초로 환산한 값이다.
  private static let window: TimeInterval = 90 * 86400

  /// 새 설정을 미동의 상태로 만든다.
  ///
  /// - Parameter clearedAt: 전체 삭제를 마지막으로 확인한 시각이다.
  init(clearedAt: Date? = nil) {
    self.clearedAt = clearedAt
  }

  /// 최근 90일에 같은 조합이 없을 때만 추가한다.
  ///
  /// - Parameters:
  ///   - place: 사용자가 숨긴 추천 장소다.
  ///   - date: 이번 선택 시각이다.
  /// - Returns: 새 감점 기록을 저장할지 나타낸다.
  mutating func dismiss(_ place: Place, at date: Date) -> Bool {
    guard
      self.enabled,
      let activity = place.recommendation,
      let id = activity.activityID,
      !id.isEmpty,
      let type = activity.activityType
    else {
      return false
    }

    self.dismissals.removeAll { $0.date < date.addingTimeInterval(-Self.window) }
    guard
      !self.dismissals.contains(where: { dismissal in
        dismissal.placeID == place.id && dismissal.activityID == id
      })
    else {
      return false
    }

    self.dismissals.append(Dismissal(placeID: place.id, activityID: id, type: type, date: date))
    return true
  }

  /// 저장과 평가의 최신 상태로 점수를 다시 계산해 중복 가점을 막는다.
  ///
  /// - Parameters:
  ///   - history: 방문별 완료 기록이다.
  ///   - saved: 장소별 현재 활동 유형과 저장 시각이다.
  ///   - date: 요청을 만들 때의 시각이다.
  /// - Returns: 점수, 최근 반응, 코드 순으로 정한 최대 두 유형이다.
  func rankedTypes(
    history: [ActivityRecord],
    saved: [(String, Date)],
    at date: Date
  ) -> [String]? {
    guard
      self.enabled
    else {
      return nil
    }

    /// 서버에서 허용하는 유형만 요청에 포함한다.
    let codes = Set(RecommendationCriteria.Activity.allCases.map(\.serverCode))
    /// 유형별 점수와 가장 최근에 반응한 시각이다.
    var scores: [String: (points: Int, latest: Date)] = [:]

    /// 기간과 삭제 기준을 통과한 신호만 합산한다.
    ///
    /// - Parameters:
    ///   - type: 계산할 활동 코드다.
    ///   - time: 발생 시각이다.
    ///   - points: 더할 점수다.
    func add(_ type: String, _ time: Date, _ points: Int) {
      guard
        codes.contains(type),
        time <= date,
        time > (self.clearedAt ?? .distantPast),
        date.timeIntervalSince(time) <= Self.window
      else {
        return
      }

      /// 기존 점수가 없으면 최초 신호부터 시작한다.
      let previous = scores[type] ?? (0, time)
      scores[type] = (previous.0 + points, max(previous.1, time))
    }

    for (type, time) in saved {
      add(type, time, 1)
    }
    for record in history {
      /// 완료 2점에 현재 평가가 좋았어요인 경우만 3점을 더한다.
      let bonus = record.completion.rating == .good ? 3 : 0
      add(record.activityType, record.completion.completedAt, 2 + bonus)
    }
    for item in self.dismissals {
      add(item.type, item.date, -3)
    }

    /// 동점에서는 최근 반응을 우선하고 시각까지 같으면 코드 오름차순이다.
    let types = scores
      .filter { $0.value.points > 0 }
      .sorted { lhs, rhs in
        if lhs.value.points != rhs.value.points {
          return lhs.value.points > rhs.value.points
        }
        if lhs.value.latest != rhs.value.latest {
          return lhs.value.latest > rhs.value.latest
        }
        return lhs.key < rhs.key
      }
      .prefix(2)
      .map(\.key)

    return types.isEmpty ? nil : types
  }
}

/// 신규 서버 계약에서만 사용할 추천 요청을 만든다.
extension RecommendationCriteria {
  /// 현재 조건과 동의 상태를 읽고 저장 장소 범위를 서버에 전달한다.
  ///
  /// - Parameters:
  ///   - center: 검색 기준 좌표다.
  ///   - deadline: 최초 제출에서 정한 마감 시각이다.
  ///   - includedIDs: 전체 검색이면 nil이고 저장 장소 검색이면 전체 저장 ID다.
  ///   - excludedIDs: 이번 탐색에서 제외한 장소 ID다.
  ///   - store: 최신 동의 상태와 활동 기록을 읽는 저장소다.
  ///   - favorites: 현재 저장 활동을 조회할 저장소다.
  ///   - date: 취향 집계 시각이다.
  /// - Returns: 시간과 대상 범위가 유효한 경우의 신규 요청이다.
  /// - Throws: 저장된 활동 정보를 읽지 못할 때 발생한다.
  func activityRequest(
    center: Coordinate,
    deadline: Date,
    includedIDs: [String]? = nil,
    excludedIDs: [String] = [],
    store: FileActivityStore,
    favorites: CoreDataFavoritesStore,
    at date: Date = Date()
  ) throws -> PlaceSearchRequest? {
    return try self.activityRequest(
      center: center,
      deadline: deadline,
      includedIDs: includedIDs,
      excludedIDs: excludedIDs,
      at: date,
      preferredTypes: { try store.preferredTypes(from: favorites, at: date) }
    )
  }

  /// 유효한 요청에만 전송 시점의 취향을 반영한다.
  ///
  /// - Parameters:
  ///   - center: 선택한 지역 또는 현재 위치다.
  ///   - deadline: 최초 제출 때 확정한 마감 시각이다.
  ///   - includedIDs: 저장 장소 검색의 전체 대상이며 전체 검색은 nil이다.
  ///   - excludedIDs: 이번 탐색에서 제외할 장소 ID다.
  ///   - date: 유효성을 확인할 현재 시각이다.
  ///   - preferredTypes: 동의한 유형만 반환하는 조회 함수다.
  /// - Returns: 기한과 대상이 유효할 때의 추천 요청이다.
  /// - Throws: 취향 조회 함수의 오류를 전달한다.
  func activityRequest(
    center: Coordinate,
    deadline: Date,
    includedIDs: [String]?,
    excludedIDs: [String],
    at date: Date,
    preferredTypes: () throws -> [String]?
  ) rethrows -> PlaceSearchRequest? {
    guard
      let time = self.time,
      !time.isOpenEnded,
      (5...180).contains(time.minutes),
      time.minutes.isMultiple(of: 5),
      deadline > date,
      includedIDs?.isEmpty != true
    else {
      return nil
    }

    /// 일반 선택 조건과 동의한 취향을 별도로 전달한다.
    let preferences = RecommendationPreferences(
      availableMinutes: time.minutes,
      deadline: deadline,
      activityTypes: self.activities.isEmpty ? nil : self.activities.map(\.serverCode).sorted(),
      preferIndoor: self.preferIndoor,
      preferredActivityTypes: try preferredTypes(),
      includedPlaceIDs: includedIDs.map { Set($0).sorted() },
      excludedPlaceIDs: excludedIDs.isEmpty ? nil : Set(excludedIDs).sorted()
    )

    return .conditions(
      center: center,
      keyword: nil,
      filters: self.filters,
      preferences: preferences
    )
  }
}
