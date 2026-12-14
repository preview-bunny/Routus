import Foundation

/// 카카오맵 REST API의 정적 지도로 장소 상세의 미니 지도 이미지를 가져온다.
nonisolated struct KakaoStaticMapService: StaticMapService {
  /// 정적 지도 API가 허용하는 이미지 최대 크기.
  private static let maximumSize = CGSize(width: 2_048, height: 1_024)

  private let client: KakaoHTTPClient

  init(client: KakaoHTTPClient = KakaoHTTPClient()) {
    self.client = client
  }

  func mapImageData(center: Coordinate, size: CGSize, scale: Int) async throws -> Data {
    let width = Int(min(max(size.width, 1), Self.maximumSize.width))
    let height = Int(min(max(size.height, 1), Self.maximumSize.height))
    let location = "\(center.longitude),\(center.latitude)"

    return try await self.client.data(
      path: "/v2/maps/staticmap",
      queryItems: [
        URLQueryItem(name: "center", value: location),
        URLQueryItem(name: "markers", value: "location:\(location)"),
        URLQueryItem(name: "size", value: "\(width)x\(height)"),
        URLQueryItem(name: "scale", value: String(min(max(scale, 1), 2))),
        URLQueryItem(name: "lv", value: "3")
      ]
    )
  }
}
