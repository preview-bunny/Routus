import Foundation

/// 지하철역 검색에 필요한 카카오 장소 응답이다.
private nonisolated struct KakaoStationSearchResponse: Decodable {
  /// 지하철역과 기준 좌표 목록이다.
  let documents: [Station]

  /// 지역 선택에 사용하는 지하철역 한 곳이다.
  struct Station: Decodable {
    /// 카카오 장소 식별자다.
    let id: String
    /// 지하철역 이름이다.
    let placeName: String
    /// 지번 주소다.
    let addressName: String?
    /// 경도 문자열이다.
    let x: String
    /// 위도 문자열이다.
    let y: String
  }
}

/// 카카오 주소 검색 API의 응답 본문.
nonisolated struct KakaoAddressSearchResponse: Decodable {
  /// 검색된 주소 목록.
  let documents: [Document]

  /// 카카오 주소 검색 응답에 담긴 주소 한 건.
  struct Document: Decodable {
    /// 전체 주소 이름.
    let addressName: String
    /// 경도 문자열.
    let x: String
    /// 위도 문자열.
    let y: String
  }
}

/// 동네(주소 검색)와 지하철역(카테고리 `SW8` 키워드 검색)에서 기준 지역 후보를 찾는다.
nonisolated struct KakaoRegionSearchService: RegionSearchService {
  /// 지하철역 카테고리 그룹 코드.
  private static let subwayCategoryGroupCode = "SW8"
  /// 한 번에 요청하는 결과 개수.
  private static let pageSize = 10

  /// 카카오 REST API를 호출하는 HTTP 클라이언트.
  private let client: KakaoHTTPClient

  /// HTTP 클라이언트로 서비스를 만든다.
  ///
  /// - Parameter client: 카카오 REST API 호출에 쓰는 HTTP 클라이언트.
  init(client: KakaoHTTPClient = KakaoHTTPClient()) {
    self.client = client
  }

  /// 지하철역과 동네를 함께 검색해 기준 지역 후보를 돌려준다.
  ///
  /// - Parameter query: 검색어.
  /// - Returns: 중복을 제거한 지역 후보 목록.
  /// - Throws: 역 검색과 동네 검색이 모두 실패하면 `ServiceError`.
  func searchRegions(matching query: String) async throws -> [SearchRegion] {
    /// 앞뒤 공백을 제거한 검색어.
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return []
    }

    // 한쪽만 실패하면 다른 쪽 결과를 보여 준다.
    async let pendingStations = Self.capture { try await self.searchStations(trimmed) }
    async let pendingAddresses = Self.capture { try await self.searchAddresses(trimmed) }
    /// 역과 동네 검색 결과를 묶은 값.
    let (stationResult, addressResult) = await (pendingStations, pendingAddresses)

    switch (stationResult, addressResult) {
    case let (.failure(error), .failure):
      throw error
    default:
      /// 역 검색으로 찾은 지역 목록.
      let found = (try? stationResult.get()) ?? []
      /// 역과 동네 결과를 합친 지역 목록.
      let regions = found + ((try? addressResult.get()) ?? [])
      /// 이미 담은 지역 ID.
      var seen = Set<String>()
      return regions.filter { seen.insert($0.id).inserted }
    }
  }

  // MARK: Private

  /// 작업의 성공과 실패를 Result로 감싼다.
  ///
  /// - Parameter work: 실행할 작업.
  /// - Returns: 작업의 성공 값 또는 오류를 담은 Result.
  private static func capture<T>(
    _ work: () async throws -> T
  ) async -> Result<T, Error> {
    do {
      return .success(try await work())
    } catch {
      return .failure(error)
    }
  }

  /// 지하철역 카테고리에서 지역 후보를 찾는다.
  ///
  /// - Parameter query: 검색어.
  /// - Returns: 지하철역 지역 후보 목록.
  /// - Throws: 요청이 실패하면 `ServiceError`.
  private func searchStations(_ query: String) async throws -> [SearchRegion] {
    /// 카카오 지하철역 검색 응답.
    let response = try await self.client.decode(
      KakaoStationSearchResponse.self,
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

  /// 주소 검색으로 동네 후보를 찾는다.
  ///
  /// - Parameter query: 검색어.
  /// - Returns: 동네 지역 후보 목록.
  /// - Throws: 요청이 실패하면 `ServiceError`.
  private func searchAddresses(_ query: String) async throws -> [SearchRegion] {
    /// 카카오 주소 검색 응답.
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
      /// 주소를 공백으로 나눈 단어 목록.
      let tokens = document.addressName.split(separator: " ").map(String.init)
      /// 주소의 마지막 단어. 동네 이름으로 쓴다.
      let name = tokens.last ?? document.addressName
      /// 동네 이름을 뺀 상위 행정구역.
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
