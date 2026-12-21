import Foundation

/// 공통 AWS 서버를 통해 지역 후보와 좌표의 표시 주소를 조회한다.
nonisolated struct URLSessionRegionService {
  /// 검색 기준 지역 후보를 담은 응답이다.
  private struct Regions: Decodable {
    /// 역과 동네를 서버가 정한 순서대로 제공한다.
    let regions: [SearchRegion]
  }

  /// 좌표에서 확인할 주소 종류와 기준점을 보낸다.
  private struct AddressRequest: Encodable {
    /// 필요한 주소에 따라 서버에서 한 종류만 조회한다.
    enum Kind: String, Encodable {
      /// 출발지에 표시할 동 단위 주소다.
      case region
      /// 장소에 표시할 도로명 또는 지번 주소다.
      case street
    }

    /// 표시할 주소의 종류다.
    let kind: Kind
    /// 기준점의 위도(도)다.
    let latitude: Double
    /// 기준점의 경도(도)다.
    let longitude: Double
  }

  /// 단일 좌표의 표시 주소 응답이다.
  private struct Address: Decodable {
    /// 확인할 수 없는 주소는 nil이다.
    let address: String?
  }

  /// 공통 AWS 요청과 오류 처리를 담당한다.
  private let client: RoutusAPIClient

  /// 장소 검색과 동일한 서버를 기본으로 사용한다.
  ///
  /// - Parameters:
  ///   - baseURL: 배포 단계까지 포함한 HTTPS 주소다.
  ///   - session: 요청을 전송할 세션이다.
  init(baseURL: URL? = RoutusAPI.baseURL, session: URLSession = .shared) {
    self.client = RoutusAPIClient(baseURL: baseURL, session: session)
  }
}

/// 서버에서 지역과 주소를 조회한다.
nonisolated extension URLSessionRegionService: RegionSearchService {
  /// 지하철역과 주소를 한 번의 서버 요청으로 찾는다.
  ///
  /// - Parameter query: 지역 선택 또는 길찾기 입력란의 검색어다.
  /// - Returns: 중복을 제거한 역 우선 검색 결과다.
  /// - Throws: 요청이 취소되거나 서버 조회에 실패하면 발생한다.
  func searchRegions(matching query: String) async throws -> [SearchRegion] {
    /// 공백만 입력하면 네트워크 요청을 생략한다.
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      !trimmed.isEmpty
    else {
      return []
    }

    /// 서버가 정리한 지역 후보 목록이다.
    let result: Regions = try await self.client.post("regions/search", body: ["query": trimmed])

    return result.regions
  }

  /// 상세 미니 지도에서 주소로 확인한 좌표와 정확도다.
  struct MapAddress: Decodable {
    /// 주소에 대응하는 좌표이며 결과가 없으면 nil이다.
    let center: Coordinate?
    /// 상세 주소를 찾으면 참이고 행정구역 중심이면 거짓이다.
    let hasSpecificAddress: Bool
  }

  /// 장소 좌표가 없을 때만 역 후보 없이 주소 한 건을 확인한다.
  ///
  /// - Parameter address: 지도 중심을 찾을 주소다.
  /// - Returns: 주소의 좌표와 상세 주소 여부다.
  /// - Throws: 주소 조회에 실패하거나 요청이 취소되면 발생한다.
  func mapAddress(_ address: String) async throws -> MapAddress {
    return try await self.client.post("regions/search", body: ["mode": "exact", "query": address])
  }

  /// 현재 위치의 동 이름을 조회한다.
  ///
  /// - Parameter coordinate: 현재 위치의 위도와 경도(도)다.
  /// - Returns: 동 단위 주소이며 결과가 없으면 nil이다.
  /// - Throws: 요청 취소 또는 조회 실패 시 발생한다.
  func address(at coordinate: Coordinate) async throws -> String? {
    return try await self.lookup(.region, at: coordinate)
  }

  /// 선택 위치의 도로명 또는 지번 주소를 보완한다.
  ///
  /// - Parameter point: 선택한 장소의 위도와 경도(도)다.
  /// - Returns: 표시할 주소이며 조회에 실패하면 nil이다.
  func streetAddress(at point: Coordinate) async -> String? {
    return try? await self.lookup(.street, at: point)
  }

  /// 선택한 종류의 주소만 조회한다.
  ///
  /// - Parameters:
  ///   - kind: 필요한 주소 종류다.
  ///   - point: 조회 기준점의 위도와 경도(도)다.
  /// - Returns: 서버에서 정리한 표시 주소다.
  /// - Throws: 좌표가 잘못되었거나 전송 또는 응답 처리에 실패하면 발생한다.
  private func lookup(_ kind: AddressRequest.Kind, at point: Coordinate) async throws -> String? {
    guard
      (-90...90).contains(point.latitude),
      (-180...180).contains(point.longitude)
    else {
      throw ServiceError.server(statusCode: 400)
    }

    /// 주소 종류와 좌표만 담은 요청이다.
    let body = AddressRequest(kind: kind, latitude: point.latitude, longitude: point.longitude)

    /// 좌표에 대응하는 주소다.
    let result: Address = try await self.client.post("locations/address", body: body)

    return result.address
  }
}
