import Foundation

/// 장소 좌표나 주소를 기준으로 카카오 지도 이미지를 조회합니다.
struct KakaoStaticMapService {
  /// 지도 요청을 만들거나 응답을 처리할 때 발생하는 오류입니다.
  enum MapError: Error {
    /// 요청에 필요한 인증 정보가 비어 있습니다.
    case missingKey
    /// 지도 중심으로 사용할 좌표를 확인할 수 없습니다.
    case locationUnavailable
    /// 요청 주소를 만들 수 없습니다.
    case invalidRequest
    /// 응답 형식이 올바르지 않거나 지도 이미지를 읽을 수 없습니다.
    case invalidResponse
    /// 서버가 요청 실패를 나타내는 HTTP 상태 코드를 반환했습니다.
    ///
    /// - Parameter statusCode: 서버가 반환한 상태 코드입니다.
    case httpStatus(Int)
  }

  /// 요청을 인증할 때 사용하는 값입니다.
  private let apiKey: String?
  /// 주소와 지도 이미지를 요청하는 네트워크 세션입니다.
  private let session: URLSession

  /// 주소 검색과 지도 이미지 조회에 사용할 서비스를 만듭니다.
  ///
  /// - Parameters:
  ///   - apiKey: 카카오 요청에 사용할 인증 정보입니다.
  ///   - session: 서버에 요청을 전송할 세션입니다.
  init(apiKey: String?, session: URLSession = .shared) {
    self.apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.session = session
  }

  /// 지도 이미지와 해당 이미지의 중심 위치를 담습니다.
  struct MapResult {
    /// 서버가 반환한 지도 이미지 데이터입니다.
    let data: Data
    /// 지도 이미지의 중심 좌표입니다.
    let center: Coordinate
    /// 지도 중심이 행정 구역 단위의 대략적인 위치인지 나타냅니다.
    let isApproximate: Bool
  }

  /// 유효한 좌표를 우선 사용하고 좌표가 없거나 유효하지 않으면 주소를 검색합니다.
  ///
  /// - Parameters:
  ///   - address: 좌표를 사용할 수 없을 때 검색할 주소입니다.
  ///   - coordinate: 지도 중심으로 사용할 위도와 경도이며 단위는 도입니다.
  /// - Returns: 지도 이미지와 중심 좌표, 대략적인 위치인지 여부입니다.
  /// - Throws: 위치 확인이나 주소 응답 해석, 지도 요청에 실패하면 오류를 던집니다.
  func mapImage(address: String?, coordinate: Coordinate?) async throws -> MapResult {
    /// 지도 이미지의 중심으로 결정한 좌표입니다.
    let center: Coordinate
    /// 장소 좌표나 구체적인 주소로 위치를 정했는지 나타냅니다.
    let hasSpecificAddress: Bool

    /// 지도 중심으로 바로 사용할 수 있는 좌표입니다.
    if let coordinate, self.isValid(coordinate) {
      center = coordinate
      hasSpecificAddress = true
    } else {
      /// 좌표를 대신해 검색할 비어 있지 않은 주소입니다.
      guard let address, !address.isEmpty else { throw MapError.locationUnavailable }
      /// 주소로 조회한 좌표와 주소 유형 판정 결과입니다.
      let result = try await self.resolve(address)
      center = result.coordinate
      hasSpecificAddress = result.hasSpecificAddress
    }

    /// 경도와 위도를 쉼표로 이어 붙인 지도 중심 값입니다.
    let point = "\(center.longitude),\(center.latitude)"
    /// 지도 중심과 크기, 확대 수준, 해상도를 지정하는 요청 항목입니다.
    let query = [
      URLQueryItem(name: "center", value: point),
      // 미니 지도 표시 크기에 맞춰 골목과 건물명을 확대하고 2배 해상도로 받습니다.
      URLQueryItem(name: "size", value: "351x168"),
      URLQueryItem(name: "lv", value: "2"),
      URLQueryItem(name: "scale", value: "2"),
    ]

    /// 지정한 범위의 지도 이미지 데이터입니다.
    let data = try await self.request("/v2/maps/staticmap", query: query)
    return MapResult(data: data, center: center, isApproximate: !hasSpecificAddress)
  }

  /// 주소 검색의 첫 번째 결과에서 유효한 좌표를 추출합니다.
  ///
  /// - Parameter address: 좌표를 검색할 주소입니다.
  /// - Returns: 위도와 경도, 구체적인 주소인지 여부입니다.
  /// - Throws: 요청이나 응답 해석에 실패하거나 유효한 좌표가 없으면 오류를 던집니다.
  private func resolve(
    _ address: String
  ) async throws -> (coordinate: Coordinate, hasSpecificAddress: Bool) {
    /// 기존 전송 세션을 공유하며 AWS에서 주소만 조회한다.
    let result = try await URLSessionRegionService(session: self.session).mapAddress(address)
    guard let coordinate = result.center, self.isValid(coordinate) else {
      throw MapError.locationUnavailable
    }
    return (coordinate, result.hasSpecificAddress)
  }

  /// 위도와 경도가 각각 허용 범위에 속하는지 검사합니다.
  ///
  /// - Parameter coordinate: 검사할 위도와 경도이며 단위는 도입니다.
  /// - Returns: 위도가 ±90도 이내이고 경도가 ±180도 이내이면 참입니다.
  private func isValid(_ coordinate: Coordinate) -> Bool {
    (-90...90).contains(coordinate.latitude) && (-180...180).contains(coordinate.longitude)
  }

  /// 카카오 서버에 요청을 전송하고 응답 상태를 검사합니다.
  ///
  /// - Parameters:
  ///   - path: 서버에서 요청할 기능의 경로입니다.
  ///   - query: 요청 주소에 추가할 검색 조건입니다.
  /// - Returns: 성공 응답의 본문 데이터입니다.
  /// - Throws: 인증 정보가 없거나 요청 생성, 전송 또는 응답 확인에 실패하면 오류를 던집니다.
  private func request(_ path: String, query: [URLQueryItem]) async throws -> Data {
    /// 비어 있지 않은 요청 인증 정보입니다.
    guard let apiKey = self.apiKey, !apiKey.isEmpty else { throw MapError.missingKey }

    /// 서버 주소와 경로, 검색 조건을 조합하는 구성 요소입니다.
    var components = URLComponents()
    components.scheme = "https"
    components.host = "dapi.kakao.com"
    components.path = path
    components.queryItems = query
    /// 검색 조건까지 포함한 요청 주소입니다.
    guard let url = components.url else { throw MapError.invalidRequest }

    /// 제한 시간을 15초로 설정한 요청입니다.
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.setValue("KakaoAK \(apiKey)", forHTTPHeaderField: "Authorization")

    /// 서버에서 받은 본문 데이터와 응답 정보입니다.
    let (data, response) = try await self.session.data(for: request)
    /// 상태 코드를 확인할 HTTP 응답입니다.
    guard let response = response as? HTTPURLResponse else { throw MapError.invalidResponse }
    guard (200..<300).contains(response.statusCode) else {
      throw MapError.httpStatus(response.statusCode)
    }
    return data
  }
}
