import Foundation

/// 지도에서 한 지점의 위치를 나타낸다.
nonisolated struct Coordinate: Codable, Equatable, Hashable, Sendable {
  /// 적도 기준 위도이며 단위는 도다.
  let latitude: Double
  /// 본초 자오선 기준 경도이며 단위는 도다.
  let longitude: Double
}

/// 장소 검색에 적용할 거리와 예산 제한이다.
nonisolated struct SearchFilters: Encodable, Equatable, Hashable, Sendable {
  /// 앱에서 주변 장소를 검색할 때 쓰는 기본 반경으로, 단위는 미터다.
  static let defaultRadiusMeters = 500

  /// 검색 기준점에서 허용할 최대 거리이며 단위는 미터다.
  var maxDistanceMeters: Int? = nil
  /// 한 사람당 쓸 수 있는 최대 금액이며 단위는 원이다.
  var maxBudgetKRWPerPerson: Int? = nil
}

/// 기존 시간 코드 또는 분과 마감 시각을 사용하는 추천 조건이다.
nonisolated struct RecommendationPreferences: Encodable, Equatable, Hashable, Sendable {
  /// 이전 앱에서 선택한 시간 구간의 서버 코드다.
  var availableTime: String? = nil
  /// 최초 제출한 시간으로 5분 단위의 5~180분이다.
  var availableMinutes: Int? = nil
  /// 재시도와 새 추천에서도 유지하는 최초 마감 시각이다.
  var deadline: Date? = nil
  /// 우선 추천할 활동의 서버 코드다.
  var activityTypes: [String]? = nil
  /// 이번 요청에서 실내 활동을 우선할지 나타낸다.
  var preferIndoor: Bool? = nil
  /// 취향 반영에 동의한 경우만 보내는 상위 두 유형이다.
  var preferredActivityTypes: [String]? = nil
  /// 생략하면 전체 장소, 빈 배열이면 대상이 없는 검색이다.
  var includedPlaceIDs: [String]? = nil
  /// 이미 공개하거나 숨긴 장소로, 포함 목록보다 우선한다.
  var excludedPlaceIDs: [String]? = nil
}

/// 장소를 찾는 방식이다.
nonisolated enum PlaceSearchMode: String, Encodable, Sendable {
  /// 검색어와 일치하는 장소를 찾는다.
  case keyword
  /// 선택한 조건에 맞는 활동을 추천받는다.
  case conditions
  /// 기준 좌표 주변의 장소를 찾는다.
  case nearby
}

/// 검색 방식에 따라 필요한 입력을 모은 요청이다.
nonisolated enum PlaceSearchRequest: Equatable, Hashable, Sendable {
  /// 기준 좌표 주변에서 검색어와 필터에 맞는 장소를 찾는다.
  case keyword(center: Coordinate, keyword: String, filters: SearchFilters)
  /// 기준 좌표와 필터 및 선택한 추천 조건으로 장소를 찾는다.
  case conditions(
    center: Coordinate,
    keyword: String?,
    filters: SearchFilters,
    preferences: RecommendationPreferences? = nil
  )
  /// 지정한 좌표 주변을 검색한다.
  case nearby(center: Coordinate)
}

/// 이번 검색의 상세 요청에만 사용하고 장소나 즐겨찾기에 저장하지 않는 서버 발급 정보다.
nonisolated struct RecommendationDetailContext: Codable, Equatable, Sendable {
  /// 앱에서 해석하거나 재구성하지 않는 검색 요약이다.
  let summary: String
  /// 서버가 검색 요약과 함께 확인할 서명이다.
  let signature: String
}

/// 장소 목록과 활동 추천을 함께 제공할 수 있는지 나타내는 검색 응답이다.
nonisolated struct PlaceSearchResponse: Equatable, Sendable {
  /// 서버가 반환한 순서의 장소 목록이다.
  let places: [Place]
  /// AI 추천을 제공할 수 없어 조건 기준 활동 또는 기존 장소만 반환한 경우 참이다.
  var recommendationUnavailable = false
  /// 조회 한도나 제한 시간으로 도보 시간을 평가하지 못한 후보가 남은 경우 참이다.
  var walkingEvaluationIncomplete = false
  /// 이전 서버 응답이나 상세를 제공하지 않는 검색에서는 nil이다.
  var detailContext: RecommendationDetailContext? = nil
}

/// 검색 결과에 표시할 장소와 추천 활동 정보다.
nonisolated struct Place: Equatable, Hashable, Sendable {
  /// 장소의 고유 식별자다.
  let id: String
  /// 화면에 표시할 장소 이름이다.
  let name: String
  /// 장소의 업종 또는 분류다.
  let category: String
  /// 지도에 표시할 장소의 좌표다.
  let coordinate: Coordinate
  /// 검색 기준점에서 장소까지의 거리이며 단위는 미터다.
  let distanceMeters: Int?
  /// 서버에서 제공한 장소의 상세 정보다.
  let details: PlaceDetails?
  /// 이 장소에서 추천하는 활동이다.
  let recommendation: Recommendation?
}

/// 장소 상세 화면에 표시할 부가 정보다.
nonisolated struct PlaceDetails: Decodable, Equatable, Hashable, Sendable {
  /// 장소의 주소다.
  let address: String?
  /// 장소를 소개하는 짧은 설명이다.
  let summary: String?
  /// 대표 사진을 불러올 주소다.
  let imageURL: URL?
  /// 방문자가 매긴 평점이다.
  let rating: Double?
  /// 등록된 리뷰 수다.
  let reviewCount: Int?
  /// 영업시간 안내 문구다.
  let openingHoursText: String?
  /// 한 사람당 예상 비용이며 단위는 원이다.
  let priceKRWPerPerson: Int?

  /// 장소 상세 응답의 필드 이름이다.
  private enum CodingKeys: String, CodingKey {
    /// 서버와 앱이 같은 이름을 사용하는 상세 항목이다.
    case address, summary, rating, reviewCount, openingHoursText, priceKRWPerPerson
    /// 서버의 사진 주소 필드에 대응한다.
    case imageURL = "imageUrl"
  }
}

/// 장소에서 할 수 있는 활동과 최종 검증 당시의 시간·비용을 담는다.
nonisolated struct Recommendation: Decodable, Equatable, Hashable, Sendable {
  /// 장소 데이터의 활동을 식별하며 개별 실행 기록과 구분한다.
  var activityID: String? = nil
  /// 선호도와 통계에 사용하는 활동 유형 코드다.
  var activityType: String? = nil
  /// 사용자에게 표시할 활동 이름이다.
  let activityName: String
  /// 서버가 매긴 1부터 시작하는 추천 순위다.
  var rank: Int? = nil
  /// 조건 기준 추천은 AI 이유를 생략한다.
  var reason: String? = nil
  /// 기준점에서 목적지까지 편도 도보 시간이며 단위는 초다.
  var walkingDurationSeconds: Int? = nil
  /// 현장 활동 시간이며 단위는 초다.
  let estimatedDurationSeconds: Int?
  /// 도보와 현장 활동을 합한 시간이며 단위는 초다.
  var totalDurationSeconds: Int? = nil
  /// 1인 필수 비용이며 단위는 원이다. 미확인과 무료를 구분한다.
  let estimatedCostKRWPerPerson: Int?
  /// 서버가 마지막으로 활동 가능 여부를 확인한 시각이다.
  var calculatedAt: Date? = nil
  /// 활동 종료까지 영업 일정을 확인했는지 나타낸다.
  var hoursVerified: Bool? = nil
  /// 적용한 영업 구간이 시작되는 시각이다.
  var earliestArrivalAt: Date? = nil
  /// 마감과 영업 일정에 맞춰 입장할 수 있는 마지막 시각이다.
  var latestArrivalAt: Date? = nil
}

// MARK: - Favorites persistence

/// 즐겨찾기 저장소에서 장소를 기록하고 복원할 수 있게 한다.
extension Place: Codable {}
/// 즐겨찾기에 포함된 장소 부가 정보를 인코딩한다.
extension PlaceDetails: Encodable {}
/// 즐겨찾기와 함께 추천 활동을 인코딩한다.
extension Recommendation: Encodable {}
