import Foundation

/// 기기 좌표에 해당하는 동 단위 주소를 카카오에서 조회합니다.
nonisolated struct KakaoLocationAddressService {
  /// 같은 좌표의 법정동과 행정동을 담은 응답입니다.
  struct Response: Decodable {
    /// 좌표에 해당하는 지역 한 건입니다.
    struct Region: Decodable {
      /// 법정동은 B, 행정동은 H로 구분합니다.
      let regionType: String
      /// 시도부터 동까지 포함한 전체 지역 이름입니다.
      let addressName: String
    }

    /// 좌표에 해당하는 지역 목록입니다.
    let documents: [Region]

    /// 법정동을 우선하고 서울특별시는 서울로 줄여 표시합니다.
    var displayAddress: String? {
      /// 공백을 제거한 지역 이름과 지역 구분입니다.
      let regions = self.documents.filter {
        !$0.addressName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }
      /// 지번 주소에 사용하는 법정동 또는 사용 가능한 첫 지역입니다.
      let region = regions.first { $0.regionType == "B" } ?? regions.first
      /// 지역 이름을 시도, 시군구, 읍면동 등으로 나눈 목록입니다.
      guard var parts = region?.addressName.split(whereSeparator: { $0.isWhitespace }) else {
        return nil
      }
      if parts.first == "서울특별시" { parts[0] = "서울" }
      return parts.joined(separator: " ")
    }
  }

  /// 지역 조회 요청을 전송하는 클라이언트입니다.
  private let client = KakaoHTTPClient()

  /// 현재 좌표를 동 단위 주소로 변환합니다.
  ///
  /// - Parameter coordinate: 기기에서 확인한 위도와 경도이며 단위는 도입니다.
  /// - Returns: 출발란에 표시할 주소이며 지역을 찾지 못하면 nil입니다.
  /// - Throws: 지역 조회 요청 또는 응답 해석에 실패하면 오류를 던집니다.
  func address(at coordinate: Coordinate) async throws -> String? {
    /// 경도와 위도 순으로 요청한 지역 조회 결과입니다.
    let response = try await self.client.decode(
      Response.self,
      path: "/v2/local/geo/coord2regioncode.json",
      queryItems: [
        URLQueryItem(name: "x", value: String(coordinate.longitude)),
        URLQueryItem(name: "y", value: String(coordinate.latitude))
      ]
    )
    return response.displayAddress
  }
}
