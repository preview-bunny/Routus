import CoreLocation
import Foundation

/// 지역과 추천 조건에 맞는 샘플 장소를 검색한다.
struct SamplePlaceSearchService {
  /// 샘플 장소 좌표의 기준점인 성수 지역 중심이다.
  static let center = Coordinate(latitude: 37.5446, longitude: 127.0561)

  /// 즐겨찾기 배치를 확인할 때 사용할 예시 평점이다.
  static let exampleRating = 4.7

  /// 샘플 추천에 적용할 시간과 예산 및 활동 조건이다.
  var criteria = RecommendationCriteria()

  /// 지정한 공통 사례를 재생할 때만 사용하는 고정 서울 시각이다.
  var clock: Date? { self.example?.clock }

  /// 조건 검색에서 그대로 재생할 HTTP 응답이다.
  private var example: Example?

  /// 기존 화면 미리보기용 장소와 조건을 사용한다.
  ///
  /// - Parameter criteria: 샘플 장소에 적용할 조건.
  init(criteria: RecommendationCriteria = RecommendationCriteria()) {
    self.criteria = criteria
  }

  /// 공통 응답에서 지정한 사례만 골라 고정 시각과 함께 준비한다.
  ///
  /// - Parameters:
  ///   - caseID: 공통 사례의 식별자. 예를 들어 saved, ten, partialFallback.
  ///   - fileURL: 별도 검증 파일 경로. 생략하면 앱에 포함된 사례를 읽는다.
  /// - Throws: 파일이 없거나 시각·사례·응답을 읽을 수 없으면 발생한다.
  init(caseID: String, fileURL: URL? = nil) throws {
    /// 앱과 명령행 검사에서 같은 원본 JSON을 사용한다.
    guard
      let url = fileURL ?? Bundle.main.url(
        forResource: "recommendation-cases",
        withExtension: "json"
      )
    else {
      throw CocoaError(.fileNoSuchFile)
    }

    /// 사례의 body만 실제 검색 응답으로 전달한다.
    let document = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    guard
      let root = document as? [String: Any],
      let timestamp = root["clock"] as? String,
      let clock = ISO8601DateFormatter().date(from: timestamp),
      let cases = root["cases"] as? [[String: Any]],
      let selected = cases.first(where: { $0["id"] as? String == caseID }),
      let status = selected["status"] as? Int,
      let body = selected["body"] as? [String: Any]
    else {
      throw CocoaError(.fileReadCorruptFile)
    }

    self.example = Example(
      clock: clock,
      status: status,
      data: try JSONSerialization.data(withJSONObject: body)
    )
  }

  /// 카테고리별 샘플에서 추천 화면에 표시할 예시를 가져온다.
  ///
  /// - Parameter category: 현재 추천 후보의 장소 카테고리다.
  /// - Returns: 화면 표시용 예시 추천이며, 분류가 확인되면 해당 샘플을 사용한다.
  static func exampleRecommendation(for category: String) -> Recommendation {
    guard
      let categoryGroup = PlaceCategoryGroup(category: category),
      let group = self.groups.first(where: { $0.image == categoryGroup.rawValue }),
      let venue = group.venues.first
    else {
      return Recommendation(
        activityName: "주변 장소 둘러보기",
        reason: "잠깐 들러 주변 분위기를 둘러보는 활동 예시예요.",
        estimatedDurationSeconds: 30 * 60,
        estimatedCostKRWPerPerson: 5_000
      )
    }

    return Recommendation(
      activityName: group.activityName,
      reason: group.reason,
      estimatedDurationSeconds: venue.minutes * 60,
      estimatedCostKRWPerPerson: venue.price
    )
  }
}

/// 예제 데이터를 사용해 장소 검색에 응답한다.
extension SamplePlaceSearchService: PlaceSearchService {
  /// 지정한 조건 검색 사례를 재생하거나 기존 샘플을 거리순으로 조회한다.
  ///
  /// - Parameter request: 검색 방식과 기준점 및 필터를 담은 요청.
  /// - Returns: 조건을 통과한 장소가 담긴 응답.
  /// - Throws: 요청 취소, 사례의 HTTP 오류 또는 본문 검증 실패 시 발생한다.
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    try Task.checkCancellation()

    if case .conditions = request, let example = self.example {
      return try PlaceSearchResponse.decode(
        status: example.status,
        data: example.data,
        requiresActivity: true
      )
    }

    /// 거리를 계산할 검색 기준 좌표다.
    let origin: Coordinate
    /// 장소 또는 활동 이름에서 찾을 검색어다.
    let keyword: String?
    /// 거리와 예산을 제한할 검색 조건이다.
    let filters: SearchFilters
    /// 검색 결과에 추천 활동을 포함할지 나타낸다.
    let recommends: Bool

    switch request {
    case let .conditions(center, term, selectedFilters, _):
      (origin, keyword, filters, recommends) = (center, term, selectedFilters, true)
    case let .keyword(center, term, selectedFilters):
      (origin, keyword, filters, recommends) = (center, term, selectedFilters, false)
    case .nearby(let center):
      (origin, keyword, filters, recommends) = (center, nil, SearchFilters(), false)
    }

    /// 직선거리 계산에 사용할 기준 위치다.
    let location = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
    /// 앞뒤 공백을 제거한 검색어다.
    let term = keyword?.trimmingCharacters(in: .whitespacesAndNewlines)

    /// 검색 조건을 통과한 샘플 장소 목록이다.
    let places = Self.groups.flatMap { group in
      group.venues.compactMap { venue -> Place? in
        /// 샘플 장소의 표시 주소다.
        let address = "서울 성동구 성수동"
        /// 해당 분류에 연결된 추천 활동 이름이다.
        let event = group.activityName
        /// 검색어와 대조할 장소 이름과 분류 및 활동 이름이다.
        let text = "\(venue.name) \(group.category) \(event)"
        if let term, !term.isEmpty, !text.localizedCaseInsensitiveContains(term) {
          return nil
        }

        /// 기준점에 장소별 위도와 경도 차이를 더한 좌표다.
        let coordinate = Coordinate(
          latitude: Self.center.latitude + venue.latitudeOffset,
          longitude: Self.center.longitude + venue.longitudeOffset
        )

        /// 검색 기준점과 거리를 비교할 장소 위치다.
        let point = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        /// 검색 기준점에서 장소까지의 직선거리이며 단위는 미터다.
        let distance = Int(location.distance(from: point).rounded())

        if let maxDistance = filters.maxDistanceMeters, distance > maxDistance {
          return nil
        }
        if let maxBudget = filters.maxBudgetKRWPerPerson, venue.price > maxBudget {
          return nil
        }
        if case .nearby = request, distance > 1_000 {
          return nil
        }
        if recommends && !self.matches(venue, activities: group.activities) {
          return nil
        }

        /// 조건 검색 결과에 포함할 추천 활동이다.
        let recommendation = recommends && venue.hasRecommendation
          ? Recommendation(
            activityName: event,
            reason: group.reason,
            estimatedDurationSeconds: venue.minutes * 60,
            estimatedCostKRWPerPerson: venue.price
          )
          : nil

        return Place(
          id: "sample-\(group.image)-\(venue.number)",
          name: venue.name,
          category: group.category,
          coordinate: coordinate,
          distanceMeters: distance,
          details: PlaceDetails(
            address: address,
            summary: group.reason,
            imageURL: URL(string: "routus-sample://\(group.image)"),
            rating: 4.4 + Double(venue.number) / 10,
            reviewCount: nil,
            openingHoursText: nil,
            priceKRWPerPerson: venue.price
          ),
          recommendation: recommendation
        )
      }
    }

    return PlaceSearchResponse(
      places: places.sorted { lhs, rhs in
        (lhs.distanceMeters ?? 0, lhs.id) < (rhs.distanceMeters ?? 0, rhs.id)
      }
    )
  }

  /// 장소가 남은 시간과 최소 예산 및 활동 조건에 맞는지 판별한다.
  ///
  /// - Parameters:
  ///   - venue: 입력 조건과 비교할 샘플 장소.
  ///   - activities: 해당 분류가 제공하는 활동 종류.
  /// - Returns: 입력 조건에 맞으면 참.
  private func matches(
    _ venue: Venue,
    activities: Set<RecommendationCriteria.Activity>
  ) -> Bool {
    if let seconds = self.criteria.time?.maximumSeconds, venue.minutes * 60 > seconds {
      return false
    }
    if let minimum = self.criteria.budget?.minimum, venue.price < minimum {
      return false
    }
    return self.criteria.activities.isEmpty
      || !self.criteria.activities.isDisjoint(with: activities)
  }
}

/// 샘플 장소와 분류별 추천 정보를 정의한다.
private extension SamplePlaceSearchService {
  /// 공통 사례 한 건의 기준 시각과 서버 응답이다.
  struct Example {
    /// 응답을 재현할 기준 시각이다.
    let clock: Date
    /// HTTP 상태 코드다.
    let status: Int
    /// 성공 또는 오류 본문의 JSON 데이터다.
    let data: Data
  }

  /// 샘플 장소 한 곳의 검색 데이터를 나타낸다.
  struct Venue {
    /// 분류 안에서 장소를 구분하는 번호다.
    let number: Int
    /// 목록에 표시할 장소 이름이다.
    let name: String
    /// 예상 1인 비용이며 단위는 원이다.
    let price: Int
    /// 예상 활동 시간이며 단위는 분이다.
    let minutes: Int
    /// 기준 위도와의 차이이며 단위는 도다.
    let latitudeOffset: Double
    /// 기준 경도와의 차이이며 단위는 도다.
    let longitudeOffset: Double
    /// 이 장소에 추천 활동 설명을 제공할지 나타낸다.
    var hasRecommendation = true

    /// 검색에 사용할 샘플 장소를 구성한다.
    ///
    /// - Parameters:
    ///   - number: 분류 내 장소 번호.
    ///   - name: 장소의 표시 이름.
    ///   - price: 예상 1인 비용(원).
    ///   - minutes: 활동 시간(분).
    ///   - lat: 기준점과의 위도 차이(도).
    ///   - lon: 기준점과의 경도 차이(도).
    ///   - hasRecommendation: 추천 활동 정보를 제공할지 여부.
    init(
      _ number: Int,
      _ name: String,
      _ price: Int,
      _ minutes: Int,
      _ lat: Double,
      _ lon: Double,
      hasRecommendation: Bool = true
    ) {
      self.number = number
      self.name = name
      self.price = price
      self.minutes = minutes
      self.latitudeOffset = lat
      self.longitudeOffset = lon
      self.hasRecommendation = hasRecommendation
    }
  }

  /// 같은 분류의 샘플 장소와 추천 정보를 묶는다.
  struct Group {
    /// 분류별 사진 에셋을 구분하는 이름이다.
    let image: String
    /// 목록에서 사용할 장소 분류다.
    let category: String
    /// 이 분류의 추천 활동 이름이다.
    let activityName: String
    /// 해당 활동을 추천하는 이유다.
    let reason: String
    /// 이 분류에 해당하는 활동 조건이다.
    let activities: Set<RecommendationCriteria.Activity>
    /// 이 분류에 속하는 샘플 장소들이다.
    let venues: [Venue]
  }

  /// 검색할 전체 장소를 분류별로 보관한다.
  static let groups: [Group] = [
    Group(
      image: "cafe",
      category: "카페",
      activityName: "커피 마시며 쉬기",
      reason: "햇살 드는 자리에서 커피 한 잔과 함께 잠깐 쉬어가기 좋아요.",
      activities: [.rest, .date, .solo],
      venues: [
        Venue(1, "리프 카페", 8_000, 25, 0.001, 0.002),
        Venue(2, "유리정원 커피", 13_000, 45, -0.001, 0.002),
        Venue(3, "성수 다락", 9_000, 30, 0.001, -0.003),
        Venue(4, "느린 오후", 21_000, 65, 0.002, 0.004),
        Venue(5, "초록창 커피", 12_000, 40, -0.003, -0.004, hasRecommendation: false)
      ]
    ),
    Group(
      image: "walk",
      category: "산책",
      activityName: "천천히 산책하기",
      reason: "그늘과 벤치가 있는 길이라 걸으면서 기분을 전환하기 좋아요.",
      activities: [.walk, .rest, .solo, .date],
      venues: [
        Venue(1, "성수 강바람 산책로", 0, 20, -0.004, 0.003),
        Venue(2, "뚝섬 노을마루", 0, 50, -0.006, 0.007),
        Venue(3, "서울숲 초록길", 0, 75, -0.005, -0.006),
        Venue(4, "성수 잔디마당", 0, 15, 0.002, -0.001),
        Venue(5, "물빛 데크길", 0, 40, -0.006, 0.002)
      ]
    ),
    Group(
      image: "gallery",
      category: "전시",
      activityName: "작은 전시 관람하기",
      reason: "한 공간에서 작품을 여유 있게 살펴볼 수 있는 전시예요.",
      activities: [.culture, .date, .solo],
      venues: [
        Venue(1, "여백 갤러리", 0, 25, 0.002, 0.001),
        Venue(2, "빛결 전시실", 14_000, 50, -0.002, 0.002),
        Venue(3, "오후 사진관 전시", 9_000, 35, -0.004, -0.001),
        Venue(4, "선과 면 아트룸", 18_000, 75, 0.002, -0.005),
        Venue(5, "성수 작은 미술실", 7_000, 30, 0.005, 0.004)
      ]
    ),
    Group(
      image: "food",
      category: "식당",
      activityName: "근처에서 식사하기",
      reason: "이동 시간이 짧은 곳에서 든든하게 식사할 수 있어요.",
      activities: [.food, .date, .solo],
      venues: [
        Venue(1, "보리 성수", 9_000, 25, 0.001, 0.000),
        Venue(2, "두 그릇 식탁", 16_000, 45, 0.003, -0.002),
        Venue(3, "윤슬 키친", 26_000, 65, -0.004, 0.004),
        Venue(4, "성수 한 상", 35_000, 85, -0.003, 0.001),
        Venue(5, "점심의 식탁", 12_000, 30, 0.002, 0.006)
      ]
    ),
    Group(
      image: "book",
      category: "책방",
      activityName: "책 구경하고 쉬기",
      reason: "조용한 책방에서 관심 있는 책을 골라 잠깐 쉬어갈 수 있어요.",
      activities: [.rest, .culture, .solo],
      venues: [
        Venue(1, "느린 책갈피", 0, 20, 0.001, -0.002),
        Venue(2, "종이숲 책방", 16_000, 40, -0.003, -0.002),
        Venue(3, "문장 사이", 20_000, 55, 0.003, 0.004),
        Venue(4, "하루 한 페이지", 6_000, 25, -0.001, -0.005),
        Venue(5, "창가 독립서점", 0, 40, 0.004, -0.005)
      ]
    ),
    Group(
      image: "workshop",
      category: "공방",
      activityName: "작은 작품 만들어 보기",
      reason: "재료를 손으로 만지면서 가져갈 작은 작품을 만들 수 있어요.",
      activities: [.culture, .date],
      venues: [
        Venue(1, "흙의 시간", 38_000, 75, 0.002, 0.003),
        Venue(2, "성수 작은 도예실", 45_000, 105, -0.004, 0.005),
        Venue(3, "흰 접시 작업실", 28_000, 50, 0.003, 0.001),
        Venue(4, "손끝 공방", 25_000, 45, -0.005, -0.004),
        Venue(5, "푸른 유약 스튜디오", 49_000, 145, 0.005, 0.006)
      ]
    )
  ]
}
