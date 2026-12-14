import Foundation

// MARK: - Response models

nonisolated struct KakaoPlaceSearchResponse: Decodable {
  let documents: [KakaoPlaceDocument]
}

nonisolated struct KakaoPlaceDocument: Decodable {
  let id: String
  let placeName: String
  let categoryName: String?
  let categoryGroupName: String?
  let phone: String?
  let addressName: String?
  let roadAddressName: String?
  let x: String
  let y: String
  let placeUrl: String?
  let distance: String?
}

// MARK: - Service

/// 카카오 로컬 API로 키워드·카테고리·현재 위치 기반 장소를 검색한다.
nonisolated struct KakaoPlaceSearchService: PlaceSearchService {
  /// 위치만 전달되는 검색(`가까운 곳`)에서 사용할 기본값. 화면이 아닌 서비스가 관리한다.
  struct NearbyPolicy: Sendable {
    var categoryGroupCodes = ["CE7", "FD6", "CT1", "AT4"]
    var radiusMeters = 1_000
    var maximumResults = 30
  }

  static let keywordDefaultRadiusMeters = 5_000
  static let maximumRadiusMeters = 20_000
  static let pageSize = 15

  private let client: KakaoHTTPClient
  private let nearbyPolicy: NearbyPolicy

  init(client: KakaoHTTPClient = KakaoHTTPClient(), nearbyPolicy: NearbyPolicy = NearbyPolicy()) {
    self.client = client
    self.nearbyPolicy = nearbyPolicy
  }

  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    switch request {
    case let .keyword(center, keyword, filters):
      let places = try await self.searchKeyword(
        keyword,
        center: center,
        radius: filters.maxDistanceMeters ?? Self.keywordDefaultRadiusMeters
      )
      return PlaceSearchResponse(places: places)

    case let .conditions(center, keyword, filters):
      let radius = filters.maxDistanceMeters ?? self.nearbyPolicy.radiusMeters
      if let keyword = keyword, !keyword.isEmpty {
        let places = try await self.searchKeyword(keyword, center: center, radius: radius)
        return PlaceSearchResponse(places: places)
      }
      let places = try await self.searchCategories(center: center, radius: radius)
      return PlaceSearchResponse(places: places)

    case let .nearby(center):
      let places = try await self.searchCategories(
        center: center,
        radius: self.nearbyPolicy.radiusMeters
      )
      return PlaceSearchResponse(places: places)
    }
  }

  // MARK: Keyword

  private func searchKeyword(
    _ keyword: String,
    center: Coordinate,
    radius: Int
  ) async throws -> [Place] {
    let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return []
    }
    let response = try await self.client.decode(
      KakaoPlaceSearchResponse.self,
      path: "/v2/local/search/keyword.json",
      queryItems: Self.locationQueryItems(center: center, radius: radius) + [
        URLQueryItem(name: "query", value: trimmed),
        URLQueryItem(name: "sort", value: "distance"),
        URLQueryItem(name: "size", value: String(Self.pageSize))
      ]
    )
    return Self.places(from: response.documents, center: center)
  }

  // MARK: Category

  private func searchCategories(center: Coordinate, radius: Int) async throws -> [Place] {
    let codes = self.nearbyPolicy.categoryGroupCodes
    let results: [Result<[Place], Error>] = await withTaskGroup(
      of: Result<[Place], Error>.self
    ) { group in
      for code in codes {
        group.addTask {
          do {
            return .success(try await self.searchCategory(code, center: center, radius: radius))
          } catch {
            return .failure(error)
          }
        }
      }
      var collected: [Result<[Place], Error>] = []
      for await result in group {
        collected.append(result)
      }
      return collected
    }

    try Task.checkCancellation()

    var places: [Place] = []
    var firstError: Error?
    for result in results {
      switch result {
      case let .success(found):
        places.append(contentsOf: found)
      case let .failure(error):
        firstError = firstError ?? error
      }
    }
    // 일부 카테고리만 실패하면 성공한 결과를 보여 주고, 전부 실패하면 오류를 전달한다.
    if places.isEmpty, let firstError = firstError {
      throw firstError
    }

    var seen = Set<String>()
    let unique = places.filter { seen.insert($0.id).inserted }
    let sorted = unique.sorted { ($0.distanceMeters ?? .max) < ($1.distanceMeters ?? .max) }
    return Array(sorted.prefix(self.nearbyPolicy.maximumResults))
  }

  private func searchCategory(
    _ code: String,
    center: Coordinate,
    radius: Int
  ) async throws -> [Place] {
    let response = try await self.client.decode(
      KakaoPlaceSearchResponse.self,
      path: "/v2/local/search/category.json",
      queryItems: Self.locationQueryItems(center: center, radius: radius) + [
        URLQueryItem(name: "category_group_code", value: code),
        URLQueryItem(name: "sort", value: "distance"),
        URLQueryItem(name: "size", value: String(Self.pageSize))
      ]
    )
    return Self.places(from: response.documents, center: center)
  }

  // MARK: Mapping

  static func locationQueryItems(center: Coordinate, radius: Int) -> [URLQueryItem] {
    let clamped = min(max(radius, 0), self.maximumRadiusMeters)
    return [
      URLQueryItem(name: "x", value: String(center.longitude)),
      URLQueryItem(name: "y", value: String(center.latitude)),
      URLQueryItem(name: "radius", value: String(clamped))
    ]
  }

  static func places(from documents: [KakaoPlaceDocument], center: Coordinate) -> [Place] {
    return documents.compactMap { self.place(from: $0, center: center) }
  }

  static func place(from document: KakaoPlaceDocument, center: Coordinate) -> Place? {
    guard let latitude = Double(document.y), let longitude = Double(document.x) else {
      return nil
    }
    let coordinate = Coordinate(latitude: latitude, longitude: longitude)
    let distance = document.distance.flatMap { Int($0) }
      ?? Int(GeoMath.distanceMeters(from: center, to: coordinate).rounded())

    // 도로명 주소를 우선하고, 없으면 지번 주소를 사용한다.
    let address = Self.nonEmpty(document.roadAddressName) ?? Self.nonEmpty(document.addressName)
    let details = PlaceDetails(
      address: address,
      summary: nil,
      imageURL: nil,
      rating: nil,
      reviewCount: nil,
      openingHoursText: nil,
      priceKRWPerPerson: nil
    )

    return Place(
      id: document.id,
      name: document.placeName,
      category: Self.displayCategory(
        categoryName: document.categoryName,
        groupName: document.categoryGroupName
      ),
      coordinate: coordinate,
      distanceMeters: distance,
      details: details,
      recommendation: nil
    )
  }

  /// `음식점 > 카페 > 커피전문점`처럼 계층으로 오는 카테고리에서 화면에 보여줄 이름을 고른다.
  static func displayCategory(categoryName: String?, groupName: String?) -> String {
    let parts = (categoryName ?? "")
      .components(separatedBy: ">")
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    if parts.count >= 2 {
      return parts[1]
    }
    return parts.first ?? Self.nonEmpty(groupName) ?? "장소"
  }

  private static func nonEmpty(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else {
      return nil
    }
    return value
  }
}
