import Foundation

// MARK: - Response models

/// 카카오 장소 검색 API의 응답 본문.
nonisolated struct KakaoPlaceSearchResponse: Decodable {
  /// 검색된 장소 목록.
  let documents: [KakaoPlaceDocument]
}

/// 카카오 장소 검색 응답에 담긴 장소 한 건.
nonisolated struct KakaoPlaceDocument: Decodable {
  /// 카카오 장소 ID.
  let id: String
  /// 장소 이름.
  let placeName: String
  /// `음식점 > 카페`처럼 계층으로 된 카테고리 이름.
  let categoryName: String?
  /// 대분류 카테고리 이름.
  let categoryGroupName: String?
  /// 전화번호.
  let phone: String?
  /// 지번 주소.
  let addressName: String?
  /// 도로명 주소.
  let roadAddressName: String?
  /// 경도 문자열.
  let x: String
  /// 위도 문자열.
  let y: String
  /// 카카오맵 장소 상세 페이지 주소.
  let placeUrl: String?
  /// 검색 기준점에서의 직선거리(미터) 문자열.
  let distance: String?
}

// MARK: - Service

/// 카카오 로컬 API로 키워드·카테고리·현재 위치 기반 장소를 검색한다.
nonisolated struct KakaoPlaceSearchService: PlaceSearchService {
  /// 위치만 전달되는 검색(`가까운 곳`)에서 사용할 기본값. 화면이 아닌 서비스가 관리한다.
  struct NearbyPolicy: Sendable {
    /// 가까운 곳에서 조회할 카테고리 그룹 코드.
    var categoryGroupCodes = ["CE7", "FD6", "CT1", "AT4"]
    /// 가까운 곳의 검색 반경(미터).
    var radiusMeters = 1_000
    /// 가까운 곳 결과의 최대 개수.
    var maximumResults = 30
  }

  /// 키워드 검색의 기본 반경(미터).
  static let keywordDefaultRadiusMeters = 5_000
  /// 카카오 API가 허용하는 최대 반경(미터).
  static let maximumRadiusMeters = 20_000
  /// 한 번에 요청하는 결과 개수.
  static let pageSize = 15

  /// 카카오 REST API를 호출하는 HTTP 클라이언트.
  private let client: KakaoHTTPClient
  /// 가까운 곳 검색에 쓰는 조회 정책.
  private let nearbyPolicy: NearbyPolicy

  /// HTTP 클라이언트와 가까운 곳 조회 정책으로 서비스를 만든다.
  ///
  /// - Parameters:
  ///   - client: 카카오 REST API 호출에 쓰는 HTTP 클라이언트.
  ///   - nearbyPolicy: 가까운 곳 조회 정책.
  init(client: KakaoHTTPClient = KakaoHTTPClient(), nearbyPolicy: NearbyPolicy = NearbyPolicy()) {
    self.client = client
    self.nearbyPolicy = nearbyPolicy
  }

  /// 요청 모드에 맞는 카카오 로컬 검색을 실행한다.
  ///
  /// - Parameter request: 검색 요청.
  /// - Returns: 검색된 장소 목록.
  /// - Throws: 요청이 실패하면 `ServiceError`.
  func search(_ request: PlaceSearchRequest) async throws -> PlaceSearchResponse {
    switch request {
    case let .keyword(center, keyword, filters):
      /// 검색으로 찾은 장소 목록.
      let places = try await self.searchKeyword(
        keyword,
        center: center,
        radius: filters.maxDistanceMeters ?? Self.keywordDefaultRadiusMeters
      )
      return PlaceSearchResponse(places: places)

    case let .conditions(center, keyword, filters, _):
      /// 조건 검색의 반경(미터).
      let radius = filters.maxDistanceMeters ?? self.nearbyPolicy.radiusMeters
      if let keyword = keyword, !keyword.isEmpty {
        /// 검색으로 찾은 장소 목록.
        let places = try await self.searchKeyword(keyword, center: center, radius: radius)
        return PlaceSearchResponse(places: places)
      }
      /// 검색으로 찾은 장소 목록.
      let places = try await self.searchCategories(center: center, radius: radius)
      return PlaceSearchResponse(places: places)

    case let .nearby(center):
      /// 검색으로 찾은 장소 목록.
      let places = try await self.searchCategories(
        center: center,
        radius: self.nearbyPolicy.radiusMeters
      )
      return PlaceSearchResponse(places: places)
    }
  }

  // MARK: Keyword

  /// 키워드로 기준점 주변 장소를 거리순으로 검색한다.
  ///
  /// - Parameters:
  ///   - keyword: 검색어.
  ///   - center: 기준이 되는 중심 좌표.
  ///   - radius: 검색 반경(미터).
  /// - Returns: 거리순 장소 목록.
  /// - Throws: 요청이 실패하면 `ServiceError`.
  private func searchKeyword(
    _ keyword: String,
    center: Coordinate,
    radius: Int
  ) async throws -> [Place] {
    /// 앞뒤 공백을 제거한 검색어.
    let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return []
    }
    /// 카카오 장소 검색 응답.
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

  /// 정책의 카테고리를 동시에 조회해 중복을 제거하고 거리순으로 합친다.
  ///
  /// - Parameters:
  ///   - center: 검색 기준 좌표.
  ///   - radius: 검색 반경(미터).
  /// - Returns: 중복을 제거하고 거리순으로 정렬한 장소 목록.
  /// - Throws: 모든 카테고리 조회가 실패하면 처음 발생한 오류. 작업이 취소되면 `CancellationError`.
  private func searchCategories(center: Coordinate, radius: Int) async throws -> [Place] {
    /// 조회할 카테고리 그룹 코드 목록.
    let codes = self.nearbyPolicy.categoryGroupCodes
    /// 카테고리별 조회 결과.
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
      /// 완료된 카테고리 조회 결과를 모은 목록.
      var collected: [Result<[Place], Error>] = []
      for await result in group {
        collected.append(result)
      }
      return collected
    }

    try Task.checkCancellation()

    /// 성공한 카테고리의 장소를 합친 목록.
    var places: [Place] = []
    /// 처음 발생한 조회 오류.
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

    /// 이미 담은 장소 ID.
    var seen = Set<String>()
    /// 중복을 제거한 장소 목록.
    let unique = places.filter { seen.insert($0.id).inserted }
    /// 거리순으로 정렬한 장소 목록.
    let sorted = unique.sorted { ($0.distanceMeters ?? .max) < ($1.distanceMeters ?? .max) }
    return Array(sorted.prefix(self.nearbyPolicy.maximumResults))
  }

  /// 카테고리 그룹 하나를 기준점 주변에서 거리순으로 검색한다.
  ///
  /// - Parameters:
  ///   - code: 조회할 카테고리 그룹 코드.
  ///   - center: 기준이 되는 중심 좌표.
  ///   - radius: 검색 반경(미터).
  /// - Returns: 거리순 장소 목록.
  /// - Throws: 요청이 실패하면 `ServiceError`.
  private func searchCategory(
    _ code: String,
    center: Coordinate,
    radius: Int
  ) async throws -> [Place] {
    /// 카카오 장소 검색 응답.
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

  /// 기준점과 반경을 카카오 쿼리로 만든다.
  ///
  /// - Parameters:
  ///   - center: 기준이 되는 중심 좌표.
  ///   - radius: 검색 반경(미터).
  /// - Returns: x, y, radius 쿼리 항목.
  static func locationQueryItems(center: Coordinate, radius: Int) -> [URLQueryItem] {
    /// 허용 범위로 제한한 반경(미터).
    let clamped = min(max(radius, 0), self.maximumRadiusMeters)
    return [
      URLQueryItem(name: "x", value: String(center.longitude)),
      URLQueryItem(name: "y", value: String(center.latitude)),
      URLQueryItem(name: "radius", value: String(clamped))
    ]
  }

  /// 카카오 문서 목록을 앱 장소 목록으로 바꾼다.
  ///
  /// - Parameters:
  ///   - documents: 카카오 응답의 문서 목록.
  ///   - center: 직선거리를 계산할 검색 기준 좌표.
  /// - Returns: 변환할 수 있었던 장소 목록.
  static func places(from documents: [KakaoPlaceDocument], center: Coordinate) -> [Place] {
    return documents.compactMap { self.place(from: $0, center: center) }
  }

  /// 카카오 문서 하나를 앱 장소로 바꾼다.
  ///
  /// - Parameters:
  ///   - document: 카카오 응답의 문서 한 건.
  ///   - center: 직선거리를 계산할 검색 기준 좌표.
  /// - Returns: 변환한 장소. 좌표를 해석할 수 없으면 nil이다.
  static func place(from document: KakaoPlaceDocument, center: Coordinate) -> Place? {
    guard let latitude = Double(document.y), let longitude = Double(document.x) else {
      return nil
    }
    /// 문서의 좌표 문자열을 바꾼 좌표.
    let coordinate = Coordinate(latitude: latitude, longitude: longitude)
    /// 기준점에서 장소까지의 직선거리(미터).
    let distance = document.distance.flatMap { Int($0) }
      ?? Int(GeoMath.distanceMeters(from: center, to: coordinate).rounded())

    // 도로명 주소를 우선하고, 없으면 지번 주소를 사용한다.
    /// 도로명 주소. 없으면 지번 주소.
    let address = Self.nonEmpty(document.roadAddressName) ?? Self.nonEmpty(document.addressName)
    /// 장소의 부가 정보.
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
    /// 카테고리 이름을 `>` 기준으로 나눈 항목.
    let parts = (categoryName ?? "")
      .components(separatedBy: ">")
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    if parts.count >= 2 {
      return parts[1]
    }
    return parts.first ?? Self.nonEmpty(groupName) ?? "장소"
  }

  /// 공백을 제거하고 비어 있으면 nil로 바꾼다.
  ///
  /// - Parameter value: 검사할 문자열.
  /// - Returns: 공백을 제거한 문자열. 비어 있으면 nil이다.
  private static func nonEmpty(_ value: String?) -> String? {
    guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else {
      return nil
    }
    return value
  }
}
