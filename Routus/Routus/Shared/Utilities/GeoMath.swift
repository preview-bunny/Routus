import Foundation

/// 지리 좌표 계산 도구를 모아 둔다.
nonisolated enum GeoMath {
  /// 지구 평균 반지름이며 단위는 미터다.
  private static let earthRadiusMeters = 6_371_000.0

  /// 지구를 구로 가정해 두 좌표 사이의 거리를 계산한다.
  ///
  /// - Parameters:
  ///   - start: 거리를 잴 시작 좌표다.
  ///   - end: 거리를 잴 끝 좌표다.
  /// - Returns: 두 지점 사이의 거리이며 단위는 미터다.
  static func distanceMeters(from start: Coordinate, to end: Coordinate) -> Double {
    /// 출발 지점의 위도이며 단위는 라디안이다.
    let startLatitude = start.latitude * .pi / 180
    /// 도착 지점의 위도이며 단위는 라디안이다.
    let endLatitude = end.latitude * .pi / 180
    /// 두 지점의 위도 차이이며 단위는 라디안이다.
    let deltaLatitude = endLatitude - startLatitude
    /// 두 지점의 경도 차이이며 단위는 라디안이다.
    let deltaLongitude = (end.longitude - start.longitude) * .pi / 180

    /// Haversine 공식의 중간 계산 값이다.
    let a = sin(deltaLatitude / 2) * sin(deltaLatitude / 2)
      + cos(startLatitude) * cos(endLatitude)
      * sin(deltaLongitude / 2) * sin(deltaLongitude / 2)

    return 2 * self.earthRadiusMeters * atan2(sqrt(a), sqrt(1 - a))
  }
}
