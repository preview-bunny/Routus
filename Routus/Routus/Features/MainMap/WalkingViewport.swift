import Foundation

/// 북쪽을 위로 두는 전체 도보 경로의 표시 범위다.
struct WalkingViewport {
  /// 가까운 목적지는 두 단계 더 확대하되 전체 표시 경로가 들어오는 범위로 제한한다.
  let maximumLevel: Int

  /// 화면 크기가 바뀌어도 같은 경로와 여백으로 다시 맞추기 위한 입력이다.
  private let route: MapRoutePath
  /// 상단과 하단, 좌우와 버튼 영역에 필요한 여백(포인트)이다.
  private let margins: (top: Double, bottom: Double, side: Double, controls: Double)

  /// 범위를 계산할 때 사용한 지도 크기(포인트)다.
  let size: CGSize
  /// 상하단 안내창을 고려한 지도 중심이다.
  let center: Coordinate
  /// 전체 경로와 여백을 포함하는 두 모서리다.
  let bounds: [Coordinate]

  /// 두 핀과 현재 위치 점의 겹침을 검사할 화면 거리(포인트)다.
  static let pinSpacing: CGFloat = 64
  /// 겹치는 핀의 원형 문구를 좌우로 분리할 거리(포인트)다.
  static let pinOffset = 26
  /// 분리된 핀의 반지름과 테두리까지 포함한 한쪽 여백(포인트)이다.
  static let pinMargin = CGFloat(pinOffset + 22)

  /// 두 핀이 가까우면 출발 문구를 화면 바깥 방향으로 옮길 폭을 구한다.
  ///
  /// - Parameters:
  ///   - origin: 출발 핀의 좌표다.
  ///   - destination: 도착 핀의 좌표다.
  ///   - center: 화면 중앙 좌표다.
  ///   - right: 중앙에서 화면 오른쪽으로 검사 거리만큼 이동한 좌표다.
  /// - Returns: 출발 문구의 수평 이동량(포인트)이다. 도착 문구는 반대로 이동한다.
  static func departureOffset(
    origin: Coordinate,
    destination: Coordinate,
    center: Coordinate,
    right: Coordinate
  ) -> Int {
    /// 경도를 위도와 같은 거리 단위로 환산하는 계수다.
    let scale = cos(center.latitude * .pi / 180)
    /// 화면 오른쪽을 가리키는 벡터의 동쪽 성분이다.
    let east = (right.longitude - center.longitude) * scale
    /// 화면 오른쪽을 가리키는 벡터의 북쪽 성분이다.
    let north = right.latitude - center.latitude
    /// 출발지에서 도착지까지의 동쪽 변위다.
    let dx = (destination.longitude - origin.longitude) * scale
    /// 출발지에서 도착지까지의 북쪽 변위다.
    let dy = destination.latitude - origin.latitude
    guard hypot(dx, dy) < hypot(east, north) else { return 0 }
    return dx * east + dy * north >= 0 ? -Self.pinOffset : Self.pinOffset
  }

  /// 경로의 동서·남북 범위를 화면의 빈 영역에 맞춘다.
  ///
  /// - Parameters:
  ///   - origin: 도보 출발지다.
  ///   - destination: 도보 목적지다.
  ///   - points: 경로선 좌표다.
  ///   - size: 지도 크기(포인트)다.
  ///   - top: 상단 안내창과 마커 여백(포인트)이다.
  ///   - bottom: 하단 안내창과 마커 여백(포인트)이다.
  ///   - side: 양쪽 핀과 화면 가장자리 사이에 확보할 폭(포인트)이다.
  ///   - controlsWidth: 화면 오른쪽 지도 버튼에 추가로 필요한 폭(포인트)이다.
  init(
    origin: Coordinate,
    destination: Coordinate,
    points: [Coordinate],
    size: CGSize,
    top: Double,
    bottom: Double,
    side: Double,
    controlsWidth: Double = 0
  ) {
    self.size = size
    self.route = MapRoutePath(origin: origin, destination: destination, points: points)

    /// 핀 사이의 직선거리를 기준으로 표시 배율을 선택한다.
    let distance = self.route.distanceMeters
    switch distance {
    case ...100:
      self.maximumLevel = 19
    case ...200:
      self.maximumLevel = 18
    case ...500:
      self.maximumLevel = 17
    case ...1_000:
      self.maximumLevel = 16
    default:
      self.maximumLevel = 17
    }

    /// 동일 지점에서도 지도 일부만 과도하게 확대하지 않을 최소 폭(미터)이다.
    let minimumWidthMeters = distance <= 1_000 ? 60.0 : 100.0
    self.margins = (top, bottom, side, controlsWidth)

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
    for point in (self.route.displayPoints ?? points) + [destination] {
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
      minimumWidthMeters / (111_320 * max(size.width, 1))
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

  /// 지도 크기가 변하면 두 핀과 우회 구간을 모두 포함해 다시 계산한다.
  ///
  /// - Parameter size: 실제로 그릴 지도 크기(포인트)다.
  /// - Returns: 새 지도 크기에 맞춘 경로 표시 범위다.
  func resized(to size: CGSize) -> WalkingViewport {
    guard self.size.width != size.width || self.size.height != size.height else { return self }
    return WalkingViewport(
      origin: self.route.origin,
      destination: self.route.destination,
      points: self.route.points ?? [],
      size: size,
      top: self.margins.top,
      bottom: self.margins.bottom,
      side: self.margins.side,
      controlsWidth: self.margins.controls
    )
  }
}
