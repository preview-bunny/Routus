import Foundation

/// 출발지에서 목적지를 바라본 방향으로 회전한 전체 도보 경로의 표시 범위다.
struct WalkingViewport {
  /// 상하단 안내창을 고려한 지도 중심이다.
  let center: Coordinate
  /// 북쪽 기준 시계 방향 회전각(라디안)이다.
  let rotation: Double
  /// 회전 후 화면에 맞출 가로와 세로 폭을 북쪽 기준으로 나타낸 두 모서리다.
  let bounds: [Coordinate]

  /// 경로를 진행 방향 기준 좌표로 바꿔 화면의 빈 영역에 맞춘다.
  ///
  /// - Parameters:
  ///   - origin: 도보 출발지다.
  ///   - destination: 화면 위쪽에 표시할 목적지다.
  ///   - points: 경로선 좌표다.
  ///   - size: 지도 크기(포인트)다.
  ///   - top: 상단 안내창과 마커 여백(포인트)이다.
  ///   - bottom: 하단 안내창과 마커 여백(포인트)이다.
  ///   - side: 좌우 버튼과 마커 여백(포인트)이다.
  init(
    origin: Coordinate,
    destination: Coordinate,
    points: [Coordinate],
    size: CGSize,
    top: Double,
    bottom: Double,
    side: Double
  ) {
    /// 동서 거리와 남북 거리를 같은 단위로 비교할 경도 축척이다.
    let scale = max(0.001, cos(origin.latitude * .pi / 180))
    /// 진행 방향의 방위각이다.
    let angle = origin.bearing(to: destination)
    self.rotation = angle
    /// 회전된 화면의 가로축을 계산하는 값이다.
    let c = cos(angle)
    /// 회전된 화면의 세로축을 계산하는 값이다.
    let s = sin(angle)
    /// 출발점을 포함하는 좌우 범위다.
    var left = 0.0
    /// 오른쪽 경계다.
    var right = 0.0
    /// 아래쪽 경계다.
    var low = 0.0
    /// 위쪽 경계다.
    var high = 0.0
    for point in points + [destination] {
      /// 출발점에서 동쪽으로 떨어진 거리의 위도 환산값이다.
      let east = (point.longitude - origin.longitude) * scale
      /// 출발점과의 위도 차이다.
      let north = point.latitude - origin.latitude
      /// 화면에서 오른쪽으로 떨어진 거리다.
      let x = east * c - north * s
      /// 화면에서 위쪽으로 떨어진 거리다.
      let y = east * s + north * c
      left = min(left, x)
      right = max(right, x)
      low = min(low, y)
      high = max(high, y)
    }

    /// 화면 1포인트에 대응하는 위도 차이다.
    let unit = max(
      (right - left) / max(size.width - 2 * side, 64),
      (high - low) / max(size.height - top - bottom, 64),
      0.000001
    )
    /// 회전된 범위의 가로 중심이다.
    let x = (right + left) / 2
    /// 아래쪽 패널이 크면 경로가 위쪽에 놓이도록 지도 중심을 내린다.
    let y = (high + low + (top - bottom) * unit) / 2
    self.center = Coordinate(
      latitude: origin.latitude + y * c - x * s,
      longitude: origin.longitude + (x * c + y * s) / scale
    )
    /// 화면 전체의 절반에 대응하는 위도 폭이다.
    let dy = size.height * unit / 2
    /// 화면 전체의 절반에 대응하는 경도 폭이다.
    let dx = size.width * unit / (2 * scale)
    self.bounds = [
      Coordinate(latitude: self.center.latitude - dy, longitude: self.center.longitude - dx),
      Coordinate(latitude: self.center.latitude + dy, longitude: self.center.longitude + dx)
    ]
  }
}
