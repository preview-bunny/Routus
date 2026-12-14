import CoreLocation
import Foundation

struct SamplePlaceSearchService: PlaceSearchService {
  static let center = Coordinate(latitude: 37.5446, longitude: 127.0561)

  var criteria = RecommendationCriteria()
  var responseDelay: Duration = .zero

  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    if self.responseDelay > .zero {
      try await Task.sleep(for: self.responseDelay)
    }

    let origin: Coordinate
    let keyword: String?
    let filters: SearchFilters
    let recommends: Bool

    switch request {
    case let .conditions(center, term, selectedFilters):
      (origin, keyword, filters, recommends) = (center, term, selectedFilters, true)
    case let .keyword(center, term, selectedFilters):
      (origin, keyword, filters, recommends) = (center, term, selectedFilters, false)
    case .nearby(let center):
      (origin, keyword, filters, recommends) = (center, nil, SearchFilters(), false)
    }

    let location = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
    let term = keyword?.trimmingCharacters(in: .whitespacesAndNewlines)
    let places = Self.groups.flatMap { group in
      group.venues.compactMap { venue -> Place? in
        let address = "서울 성동구 성수동"
        let event = group.activityName
        let text = "\(venue.name) \(group.category) \(event)"
        if let term, !term.isEmpty, !text.localizedCaseInsensitiveContains(term) {
          return nil
        }

        let coordinate = Coordinate(
          latitude: Self.center.latitude + venue.latitudeOffset,
          longitude: Self.center.longitude + venue.longitudeOffset
        )
        let point = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let distance = Int(location.distance(from: point).rounded())

        if let maxDistance = filters.maxDistanceMeters, distance > maxDistance { return nil }
        if let maxBudget = filters.maxBudgetKRWPerPerson, venue.price > maxBudget { return nil }
        if case .nearby = request, distance > 1_000 { return nil }
        if recommends && !self.matches(venue, activities: group.activities) { return nil }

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
            priceKRWPerPerson: venue.price
          ),
          recommendation: recommendation
        )
      }
    }
    return PlaceSearchResponse(places: places.sorted {
      ($0.distanceMeters ?? 0, $0.id) < ($1.distanceMeters ?? 0, $1.id)
    })
  }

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

private extension SamplePlaceSearchService {
  struct Venue {
    let number: Int
    let name: String
    let price: Int
    let minutes: Int
    let latitudeOffset: Double
    let longitudeOffset: Double
    var hasRecommendation = true

    init(_ number: Int, _ name: String, _ price: Int, _ minutes: Int, _ lat: Double,
         _ lon: Double, hasRecommendation: Bool = true) {
      self.number = number
      self.name = name
      self.price = price
      self.minutes = minutes
      self.latitudeOffset = lat
      self.longitudeOffset = lon
      self.hasRecommendation = hasRecommendation
    }
  }

  struct Group {
    let image: String
    let category: String
    let activityName: String
    let reason: String
    let activities: Set<RecommendationCriteria.Activity>
    let venues: [Venue]
  }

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
