import Foundation

/// 표시용 GPX와 별도로 원본 응답의 좌표, 거리, 시간 및 안내 순서를 보존한다.
struct ReplayRoute: Codable {
  /// 안내를 시작한 위치다.
  let origin: Coordinate
  /// 실제 도착 조건을 확인할 장소 핀이다.
  let destination: Coordinate
  /// 경로 제공자가 반환한 보행로다.
  let coordinates: [Coordinate]
  /// 제공된 도보 거리(미터)다.
  let distance: Int
  /// 제공된 예상 소요 시간(초)이다.
  let seconds: Int
  /// 경로의 좌표 순번별 안내 문구다.
  let guidance: [Int: String]

  /// 지도 표시와 진행률 계산에 사용하는 원본 경로다.
  var route: WalkingRoute {
    WalkingRoute(
      coordinates: self.coordinates,
      distanceMeters: self.distance,
      expectedTravelTimeSeconds: self.seconds,
      guidanceByIndex: self.guidance
    )
  }
}
