import Foundation

/// 공통 AWS 서버를 통해 지역 후보와 좌표의 표시 주소를 조회한다.
nonisolated struct URLSessionRegionService: RegionSearchService {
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

  /// 기존 오류 안내에 맞춰 변환할 서버 오류다.
  private struct Failure: Decodable {
    /// 사용자 입력이나 외부 API 본문이 없는 오류 정보다.
    struct Detail: Decodable {
      /// 오류 종류를 나타내는 서버 코드다.
      let code: String
    }

    /// 요청 실패의 원인이다.
    let error: Detail
  }

  /// 배포 단계를 포함한 API Gateway 기본 주소다.
  private let baseURL: URL?
  /// 실제 요청과 모의 요청에 사용하는 세션이다.
  private let session: URLSession

  /// 장소 검색과 동일한 서버를 기본으로 사용한다.
  ///
  /// - Parameters:
  ///   - baseURL: 배포 단계까지 포함한 HTTPS 주소다.
  ///   - session: 요청을 전송할 세션이다.
  init(baseURL: URL? = RoutusAPI.baseURL, session: URLSession = .shared) {
    self.baseURL = baseURL
    self.session = session
  }

  /// 지하철역과 주소를 한 번의 서버 요청으로 찾는다.
  ///
  /// - Parameter query: 지역 선택 또는 길찾기 입력란의 검색어다.
  /// - Returns: 중복을 제거한 역 우선 검색 결과다.
  /// - Throws: 요청이 취소되거나 서버 조회에 실패하면 발생한다.
  func searchRegions(matching query: String) async throws -> [SearchRegion] {
    /// 공백만 입력하면 네트워크 요청을 생략한다.
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }
    /// 서버가 정리한 지역 후보 목록이다.
    let result: Regions = try await self.post("regions/search", body: ["query": trimmed])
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
    return try await self.post("regions/search", body: ["mode": "exact", "query": address])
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
    guard (-90...90).contains(point.latitude), (-180...180).contains(point.longitude) else {
      throw ServiceError.server(statusCode: 400)
    }
    /// 주소 종류와 좌표만 담은 요청이다.
    let body = AddressRequest(kind: kind, latitude: point.latitude, longitude: point.longitude)
    /// 좌표에 대응하는 주소다.
    let result: Address = try await self.post("locations/address", body: body)
    return result.address
  }

  /// AWS에 JSON을 전송하고 기존 화면이 처리하는 오류로 변환한다.
  ///
  /// - Parameters:
  ///   - path: 기본 주소 뒤에 추가할 API 경로다.
  ///   - body: 전송할 입력값이다.
  /// - Returns: 해석한 서버 응답이다.
  /// - Throws: 요청 취소 시 취소 오류, 그 외 실패 시 서비스 오류가 발생한다.
  private func post<Input: Encodable, Output: Decodable>(
    _ path: String,
    body: Input
  ) async throws -> Output {
    try Task.checkCancellation()
    guard let base = self.baseURL, base.scheme?.lowercased() == "https",
      let host = base.host, !host.isEmpty, base.user == nil, base.password == nil,
      base.query == nil, base.fragment == nil else { throw ServiceError.network }

    /// 주소 검색어와 좌표를 URL에 기록하지 않는 요청이다.
    var request = URLRequest(url: base.appendingPathComponent(path))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)
    /// 서버가 반환한 원본 데이터와 응답이다.
    let result: (Data, URLResponse)
    do {
      result = try await self.session.data(for: request)
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      throw ServiceError.network
    }
    try Task.checkCancellation()
    guard let http = result.1 as? HTTPURLResponse else { throw ServiceError.network }
    /// 정상 응답과 오류 코드에 같은 JSON 해석기를 사용한다.
    let decoder = JSONDecoder()
    if http.statusCode == 429 { throw ServiceError.rateLimited }
    guard http.statusCode == 200 else {
      switch try? decoder.decode(Failure.self, from: result.0).error.code {
      case "unauthorized": throw ServiceError.unauthorized
      case "service_disabled": throw ServiceError.serviceDisabled
      default: throw ServiceError.server(statusCode: http.statusCode)
      }
    }
    guard let value = try? decoder.decode(Output.self, from: result.0) else {
      throw ServiceError.decoding
    }
    return value
  }
}
