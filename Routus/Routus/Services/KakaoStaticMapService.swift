import Foundation

struct KakaoStaticMapService {
  enum MapError: Error {
    case missingKey
    case locationUnavailable
    case invalidRequest
    case invalidResponse
    case httpStatus(Int)
  }

  private struct AddressResponse: Decodable {
    struct Document: Decodable {
      let x: String
      let y: String
      let addressType: String?

      enum CodingKeys: String, CodingKey {
        case x
        case y
        case addressType = "address_type"
      }

      var hasSpecificAddress: Bool {
        self.addressType == "ROAD_ADDR" || self.addressType == "REGION_ADDR"
      }
    }

    let documents: [Document]
  }

  private let apiKey: String?
  private let session: URLSession

  init(apiKey: String?, session: URLSession = .shared) {
    self.apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.session = session
  }

  struct MapResult {
    let data: Data
    let center: Coordinate
    let isApproximate: Bool
  }

  func mapImage(address: String?, coordinate: Coordinate?) async throws -> MapResult {
    let center: Coordinate
    let hasSpecificAddress: Bool
    if let coordinate, self.isValid(coordinate) {
      center = coordinate
      hasSpecificAddress = true
    } else {
      guard let address, !address.isEmpty else { throw MapError.locationUnavailable }
      let result = try await self.resolve(address)
      center = result.coordinate
      hasSpecificAddress = result.hasSpecificAddress
    }

    let point = "\(center.longitude),\(center.latitude)"
    let query = [
      URLQueryItem(name: "center", value: point),
      // 미니 지도 표시 크기에 맞춰 골목과 건물명을 확대하고 2배 해상도로 받습니다.
      URLQueryItem(name: "size", value: "351x168"),
      URLQueryItem(name: "lv", value: "2"),
      URLQueryItem(name: "scale", value: "2"),
    ]
    let data = try await self.request("/v2/maps/staticmap", query: query)
    return MapResult(data: data, center: center, isApproximate: !hasSpecificAddress)
  }

  private func resolve(
    _ address: String
  ) async throws -> (coordinate: Coordinate, hasSpecificAddress: Bool) {
    let data = try await self.request("/v2/local/search/address.json", query: [
      URLQueryItem(name: "query", value: address),
      URLQueryItem(name: "analyze_type", value: "exact"),
      URLQueryItem(name: "size", value: "1"),
    ])
    let response = try JSONDecoder().decode(AddressResponse.self, from: data)
    guard let document = response.documents.first,
      let latitude = Double(document.y), let longitude = Double(document.x) else {
      throw MapError.locationUnavailable
    }
    let coordinate = Coordinate(latitude: latitude, longitude: longitude)
    guard self.isValid(coordinate) else { throw MapError.locationUnavailable }
    return (coordinate, document.hasSpecificAddress)
  }

  private func isValid(_ coordinate: Coordinate) -> Bool {
    (-90...90).contains(coordinate.latitude) && (-180...180).contains(coordinate.longitude)
  }

  private func request(_ path: String, query: [URLQueryItem]) async throws -> Data {
    guard let apiKey = self.apiKey, !apiKey.isEmpty else { throw MapError.missingKey }

    var components = URLComponents()
    components.scheme = "https"
    components.host = "dapi.kakao.com"
    components.path = path
    components.queryItems = query
    guard let url = components.url else { throw MapError.invalidRequest }

    var request = URLRequest(url: url, timeoutInterval: 15)
    request.setValue("KakaoAK \(apiKey)", forHTTPHeaderField: "Authorization")
    let (data, response) = try await self.session.data(for: request)
    guard let response = response as? HTTPURLResponse else { throw MapError.invalidResponse }
    guard (200..<300).contains(response.statusCode) else {
      throw MapError.httpStatus(response.statusCode)
    }
    return data
  }
}
