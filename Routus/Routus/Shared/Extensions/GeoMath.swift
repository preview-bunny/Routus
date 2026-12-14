import Foundation

nonisolated enum GeoMath {
  private static let earthRadiusMeters = 6_371_000.0

  /// 두 좌표 사이의 직선거리(미터). Haversine 공식을 사용한다.
  static func distanceMeters(from start: Coordinate, to end: Coordinate) -> Double {
    let startLatitude = start.latitude * .pi / 180
    let endLatitude = end.latitude * .pi / 180
    let deltaLatitude = endLatitude - startLatitude
    let deltaLongitude = (end.longitude - start.longitude) * .pi / 180

    let a = sin(deltaLatitude / 2) * sin(deltaLatitude / 2)
      + cos(startLatitude) * cos(endLatitude)
      * sin(deltaLongitude / 2) * sin(deltaLongitude / 2)
    return 2 * self.earthRadiusMeters * atan2(sqrt(a), sqrt(1 - a))
  }
}
