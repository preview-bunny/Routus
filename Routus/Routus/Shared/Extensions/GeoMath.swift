import Foundation

/// 지리 좌표 계산 도구를 모아 둔다.
nonisolated enum GeoMath {
  /// 지구 평균 반지름(미터).
  private static let earthRadiusMeters = 6_371_000.0

  /// 두 좌표 사이의 직선거리(미터). Haversine 공식을 사용한다.
  static func distanceMeters(from start: Coordinate, to end: Coordinate) -> Double {
    /// 출발 지점의 위도(라디안).
    let startLatitude = start.latitude * .pi / 180
    /// 도착 지점의 위도(라디안).
    let endLatitude = end.latitude * .pi / 180
    /// 두 지점의 위도 차이(라디안).
    let deltaLatitude = endLatitude - startLatitude
    /// 두 지점의 경도 차이(라디안).
    let deltaLongitude = (end.longitude - start.longitude) * .pi / 180

    /// Haversine 공식의 중간 계산 값.
    let a = sin(deltaLatitude / 2) * sin(deltaLatitude / 2)
      + cos(startLatitude) * cos(endLatitude)
      * sin(deltaLongitude / 2) * sin(deltaLongitude / 2)
    return 2 * self.earthRadiusMeters * atan2(sqrt(a), sqrt(1 - a))
  }
}
