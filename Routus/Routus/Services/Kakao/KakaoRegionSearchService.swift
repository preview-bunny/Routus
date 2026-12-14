import Foundation

nonisolated struct KakaoAddressSearchResponse: Decodable {
  let documents: [Document]

  struct Document: Decodable {
    let addressName: String
    let x: String
    let y: String
  }
}

/// 동네(주소 검색)와 지하철역(카테고리 `SW8` 키워드 검색)에서 기준 지역 후보를 찾는다.
nonisolated struct KakaoRegionSearchService: RegionSearchService {
  private static let subwayCategoryGroupCode = "SW8"
  private static let pageSize = 10

  private let client: KakaoHTTPClient

  init(client: KakaoHTTPClient = KakaoHTTPClient()) {
    self.client = client
  }

  func searchRegions(matching query: String) async throws -> [SearchRegion] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return []
    }

    // 한쪽만 실패하면 다른 쪽 결과를 보여 준다.
    async let pendingStations = Self.capture { try await self.searchStations(trimmed) }
    async let pendingAddresses = Self.capture { try await self.searchAddresses(trimmed) }
    let (stationResult, addressResult) = await (pendingStations, pendingAddresses)

    switch (stationResult, addressResult) {
    case let (.failure(error), .failure):
      throw error
    default:
      let found = (try? stationResult.get()) ?? []
      let regions = found + ((try? addressResult.get()) ?? [])
      var seen = Set<String>()
      return regions.filter { seen.insert($0.id).inserted }
    }
  }

  // MARK: Private

  private static func capture<T>(
    _ work: () async throws -> T
  ) async -> Result<T, Error> {
    do {
      return .success(try await work())
    } catch {
      return .failure(error)
    }
  }

  private func searchStations(_ query: String) async throws -> [SearchRegion] {
    let response = try await self.client.decode(
      KakaoPlaceSearchResponse.self,
      path: "/v2/local/search/keyword.json",
      queryItems: [
        URLQueryItem(name: "query", value: query),
        URLQueryItem(name: "category_group_code", value: Self.subwayCategoryGroupCode),
        URLQueryItem(name: "size", value: String(Self.pageSize))
      ]
    )
    return response.documents.compactMap { document in
      guard let latitude = Double(document.y), let longitude = Double(document.x) else {
        return nil
      }
      return SearchRegion(
        id: "station-\(document.id)",
        name: document.placeName,
        center: Coordinate(latitude: latitude, longitude: longitude),
        subtitle: document.addressName
      )
    }
  }

  private func searchAddresses(_ query: String) async throws -> [SearchRegion] {
    let response = try await self.client.decode(
      KakaoAddressSearchResponse.self,
      path: "/v2/local/search/address.json",
      queryItems: [
        URLQueryItem(name: "query", value: query),
        URLQueryItem(name: "size", value: String(Self.pageSize))
      ]
    )
    return response.documents.compactMap { document in
      guard let latitude = Double(document.y), let longitude = Double(document.x) else {
        return nil
      }
      let tokens = document.addressName.split(separator: " ").map(String.init)
      let name = tokens.last ?? document.addressName
      let subtitle = tokens.dropLast().joined(separator: " ")
      return SearchRegion(
        id: "address-\(document.x)-\(document.y)",
        name: name,
        center: Coordinate(latitude: latitude, longitude: longitude),
        subtitle: subtitle.isEmpty ? nil : subtitle
      )
    }
  }
}
