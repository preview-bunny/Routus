import Foundation

/// 북쪽을 위로 두는 전체 도보 경로의 표시 범위다.
struct WalkingViewport {
  /// 길찾기와 실시간 안내에서 전체 경로를 맞추는 방식을 구분한다.
  enum Mode {
    /// 길찾기 화면에서 경로 주변의 빈 공간을 최소화한다.
    case directions
    /// 안내 시작 시 두 핀과 경로가 모두 들어오는 범위를 우선한다.
    case guidance
  }

  /// 전체 경로를 표시할 화면의 종류다.
  let mode: Mode
  /// 상하단 안내창을 고려한 지도 중심이다.
  let center: Coordinate
  /// 전체 경로와 여백을 포함하는 두 모서리다.
  let bounds: [Coordinate]

  /// 경로의 동서·남북 범위를 화면의 빈 영역에 맞춘다.
  ///
  /// - Parameters:
  ///   - mode: 경로를 보여줄 화면의 종류다.
  ///   - origin: 도보 출발지다.
  ///   - destination: 도보 목적지다.
  ///   - points: 경로선 좌표다.
  ///   - size: 지도 크기(포인트)다.
  ///   - top: 상단 안내창과 마커 여백(포인트)이다.
  ///   - bottom: 하단 안내창과 마커 여백(포인트)이다.
  ///   - side: 양쪽 핀과 화면 가장자리 사이에 확보할 폭(포인트)이다.
  ///   - controlsWidth: 화면 오른쪽 지도 버튼에 추가로 필요한 폭(포인트)이다.
  init(
    mode: Mode = .directions,
    origin: Coordinate,
    destination: Coordinate,
    points: [Coordinate],
    size: CGSize,
    top: Double,
    bottom: Double,
    side: Double,
    controlsWidth: Double = 0
  ) {
    self.mode = mode
    /// 동서 거리와 남북 거리를 같은 단위로 비교할 경도 축척이다.
    let scale = max(0.001, cos(origin.latitude * .pi / 180))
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
      left = min(left, east)
      right = max(right, east)
      low = min(low, north)
      high = max(high, north)
    }

    /// 화면 1포인트에 대응하는 위도 차이다.
    let unit = max(
      (right - left) / max(size.width - 2 * side - controlsWidth, 64),
      (high - low) / max(size.height - top - bottom, 64),
      0.000001
    )
    /// 경로가 좁으면 중앙에 두고 오른쪽 버튼과 겹치는 만큼만 왼쪽으로 옮긴다.
    let shift = max(0, (right - left) / 2 - (size.width / 2 - side - controlsWidth) * unit)
    /// 경로를 왼쪽으로 옮기기 위해 동쪽으로 보정한 지도 중심이다.
    let x = (right + left) / 2 + shift
    /// 아래쪽 패널이 크면 경로가 위쪽에 놓이도록 지도 중심을 내린다.
    let y = (high + low + (top - bottom) * unit) / 2
    self.center = Coordinate(
      latitude: origin.latitude + y,
      longitude: origin.longitude + x / scale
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
