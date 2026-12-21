import Foundation

/// 일반 상세의 지도 중심을 결정하고 동 중심과 실제 목적지를 구분한다.
nonisolated struct PlaceMapLocationResolver {
  /// 미니 지도에 표시할 좌표와 위치 정확도다.
  struct Location {
    /// 지도 중심으로 사용할 좌표다.
    let center: Coordinate
    /// 행정구역 중심이어서 길찾기 목적지로 사용할 수 없는지 나타낸다.
    let isApproximate: Bool
  }

  /// 유효한 장소 좌표가 없을 때만 사용할 주소 검색 서비스다.
  private let regions: URLSessionRegionService

  /// 주소 검색에 사용할 서비스를 설정한다.
  ///
  /// - Parameter regions: 상세 주소를 조회할 AWS 서비스다.
  init(regions: URLSessionRegionService = URLSessionRegionService()) {
    self.regions = regions
  }

  /// 장소 좌표를 우선하고 필요한 경우에만 주소를 조회한다.
  ///
  /// - Parameters:
  ///   - coordinate: 원본 장소의 좌표다.
  ///   - address: 좌표를 사용할 수 없을 때 검색할 주소다.
  /// - Returns: 표시할 위치이며 좌표와 주소로 위치를 찾지 못하면 nil이다.
  /// - Throws: 요청이 취소되거나 주소 조회에 실패하면 발생한다.
  func resolve(coordinate: Coordinate?, address: String?) async throws -> Location? {
    try Task.checkCancellation()

    if let coordinate, coordinate.isRoutePoint {
      return Location(center: coordinate, isApproximate: false)
    }
    guard
      let query = address?.trimmingCharacters(in: .whitespacesAndNewlines),
      !query.isEmpty
    else {
      return nil
    }

    /// 상세 주소가 확인되지 않은 좌표도 지도에는 표시한다.
    let result = try await self.regions.mapAddress(query)

    guard
      let center = result.center,
      center.isRoutePoint
    else {
      return nil
    }

    return Location(center: center, isApproximate: !result.hasSpecificAddress)
  }
}
