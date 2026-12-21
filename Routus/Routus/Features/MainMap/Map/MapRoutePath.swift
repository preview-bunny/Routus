import Foundation

/// 지도에 표시할 이동 경로의 출발지, 도착지, 경로선을 나타낸다.
nonisolated struct MapRoutePath: Equatable, Sendable {
  /// 도로와 핀의 위치 차이를 점선으로 설명할 수 있는 최대 거리(미터)다.
  private static let maximumGap = 120.0

  /// 경로의 출발지 좌표다.
  let origin: Coordinate
  /// 경로의 도착지 좌표다.
  let destination: Coordinate
  /// 경로를 조회하는 동안에는 `nil`이다.
  var points: [Coordinate]?
  /// 원본 경로의 보정과 보조선 표시 방식을 결정하는 이동 수단이다.
  var mode: RouteTransportMode = .walking

  /// 확대 구간과 표시선 보정에 사용할 핀 사이의 직선거리(미터)다.
  var distanceMeters: Double {
    /// 경계에서 위경도 변환 오차가 영향을 주지 않도록 밀리미터로 반올림한 거리다.
    let millimeters = (GeoMath.distanceMeters(from: self.origin, to: self.destination) * 1_000)
      .rounded()

    return millimeters / 1_000
  }

  /// 출발 핀이 첫 보행로와 나란히 놓이면 핀부터 파란 실선으로 표시한다.
  ///
  /// 출발 좌표를 안내용 원본에 추가하지 않는다. 다른 골목으로 이어질 수 있는 간격은
  /// 실선으로 추정하지 않고 보조선으로 구분한다.
  var displayPoints: [Coordinate]? {
    if self.mode == .bicycle {
      return self.bicyclePoints
    }
    if self.mode != .walking {
      return self.points
    }
    /// 핀 바깥으로 연장된 구간을 잘라낸 표시용 선이다.
    guard
      var line = self.trimmedPoints
    else {
      return nil
    }
    guard
      let points = self.points,
      points.count >= 2,
      let first = line.first,
      first != self.origin,
      self.distanceMeters <= 1_000
    else {
      return line
    }

    /// 출발 핀에서 보정한 보행로 시작점까지의 거리(미터)다.
    let gap = GeoMath.distanceMeters(from: self.origin, to: first)
    guard
      gap <= Self.maximumGap
    else {
      return line
    }

    if gap <= 6, line.count > 1, line[1] != self.origin {
      line[0] = self.origin
    } else if self.isAlongDepartureRoad(points[0], points[1]) {
      line.insert(self.origin, at: 0)
    }
    return line
  }

  /// 자전거 경로가 출발 핀 뒤에서 시작해 핀을 다시 지나는 경우 겹치는 앞부분만 줄인다.
  ///
  /// 짧은 도로 경계 다음의 첫 직선까지 확인한다. 교차로를 지나 돌아오는 경로는 보존한다.
  private var bicyclePoints: [Coordinate]? {
    guard
      let points = self.points,
      points.count >= 2,
      GeoMath.distanceMeters(from: self.origin, to: points[0]) <= Self.maximumGap
    else {
      return self.points
    }

    /// 경도 차이를 미터로 변환하는 축척이다.
    let scale = cos(self.origin.latitude * .pi / 180) * 111_320
    for index in 0..<min(2, points.count - 1) {
      /// 출발 핀을 원점으로 한 선분 시작점의 동쪽 거리(미터)다.
      let x = (points[index].longitude - self.origin.longitude) * scale
      /// 선분 시작점의 북쪽 거리(미터)다.
      let y = (points[index].latitude - self.origin.latitude) * 111_320
      /// 선분의 동쪽 변위(미터)다.
      let dx = (points[index + 1].longitude - points[index].longitude) * scale
      /// 선분의 북쪽 변위(미터)다.
      let dy = (points[index + 1].latitude - points[index].latitude) * 111_320
      /// 선분 길이(미터)다.
      let length = hypot(dx, dy)
      guard length > 0 else { break }

      /// 선분을 따라 핀의 수직 투영점까지 전진하는 거리(미터)다.
      let along = -(x * dx + y * dy) / length
      if along >= 0, along < length, abs(x * dy - y * dx) / length <= 6 {
        return [self.origin] + points.dropFirst(index + 1)
      }
      guard length <= 6, along >= length else { break }
    }
    return points
  }

  /// 출발 핀에서 첫 연결선 또는 경로가 향하는 방향을 북쪽 기준 시계 방향 라디안으로 구한다.
  ///
  /// 좌표가 겹치면 다음 지점을 확인하고, 선분이 없으면 `nil`을 반환한다.
  var departureBearing: Double? {
    guard
      let line = self.displayPoints,
      let start = line.first
    else {
      return nil
    }

    if self.mode != .walking, start != self.origin, self.connections.first?.first == self.origin {
      return self.origin.bearing(to: start)
    }
    guard
      let next = line.dropFirst().first(where: { $0 != start })
    else {
      return nil
    }

    return start.bearing(to: next)
  }

  /// 화면에서 첫 보행 구간을 가리키도록 출발 화살표 에셋의 회전각을 구한다.
  ///
  /// 에셋의 기본 화살표는 오른쪽 위를 향한다.
  ///
  /// - Parameter cameraRotation: 카카오맵이 북쪽에서 반시계 방향으로 회전한 각도(라디안)다.
  /// - Returns: 화살표 중심에서 시계 방향으로 돌릴 각도(라디안)다. 경로가 없으면 `nil`이다.
  func departureArrowRotation(cameraRotation: Double) -> Double? {
    return self.departureBearing.map { $0 + cameraRotation - .pi / 4 }
  }

  /// 출발 핀과 첫 보행로를 연장한 직선 사이의 거리를 확인한다.
  ///
  /// - Parameters:
  ///   - start: 서버가 반환한 첫 번째 도로 좌표다.
  ///   - next: 같은 도로의 두 번째 좌표다.
  /// - Returns: 핀이 첫 도로의 연장선에서 6미터 이내에 있으면 참이다.
  private func isAlongDepartureRoad(_ start: Coordinate, _ next: Coordinate) -> Bool {
    /// 출발 위도에서 경도 1도의 길이(미터)다.
    let scale = cos(self.origin.latitude * .pi / 180) * 111_320
    /// 도로의 동쪽 변위(미터)다.
    let dx = (next.longitude - start.longitude) * scale
    /// 도로의 북쪽 변위(미터)다.
    let dy = (next.latitude - start.latitude) * 111_320
    /// 도로 시작점 기준 핀의 동쪽 위치(미터)다.
    let x = (self.origin.longitude - start.longitude) * scale
    /// 도로 시작점 기준 핀의 북쪽 위치(미터)다.
    let y = (self.origin.latitude - start.latitude) * 111_320
    /// 방향을 확인할 수 있는 첫 선분 길이(미터)다.
    let length = hypot(dx, dy)
    return length > 0 && abs(x * dy - y * dx) <= 6 * length
  }

  /// 핀을 지나 연장된 직선만 줄이고 중간 회전 지점을 보존한 경로다.
  private var trimmedPoints: [Coordinate]? {
    guard
      let points = self.points,
      points.count >= 2,
      self.distanceMeters <= 1_000
    else {
      return self.points
    }

    /// 양쪽 끝에서 각각 핀이 놓인 같은 보행로를 찾는다.
    let start = Self.displayEndpoint(self.origin, in: points, step: 1)
    /// 도착 쪽에서도 원본 좌표를 기준으로 찾는다.
    let end = Self.displayEndpoint(self.destination, in: points, step: -1)

    // 두 핀이 단일 선분의 같은 끝 너머에 있으면 반대 방향의 화살표를 그리지 않는다.
    if points.count == 2, start.index == end.index {
      /// 두 핀이 공유하는 가장 가까운 도로 끝점이다.
      let joint = points[start.index]
      /// 핀에서 더 멀리 떨어진 반대쪽 끝점이다.
      let other = points[1 - start.index]
      if [self.origin, self.destination].allSatisfy({ pin in
        /// 점선으로 표시할 핀과 도로 사이 거리(미터)다.
        let gap = GeoMath.distanceMeters(from: pin, to: joint)
        return gap <= Self.maximumGap && gap < GeoMath.distanceMeters(from: pin, to: other)
      }) {
        return [joint]
      }
    }

    guard
      start.index < end.index
    else {
      return points
    }

    if end.index == start.index + 1 && start.fraction + end.fraction >= 1 {
      return points
    }

    /// 두 핀 사이에 남은 경로의 굴곡을 그대로 유지한다.
    var visible = Array(points[start.index...end.index])
    visible[0] = start.point
    visible[visible.count - 1] = end.point

    // 미세한 좌표 오차만 핀에 맞춘다. 별도 진입로는 보조선으로 구분한다.
    if GeoMath.distanceMeters(from: start.point, to: self.origin) < 3 {
      visible[0] = self.origin
    }
    if GeoMath.distanceMeters(from: end.point, to: self.destination) < 3 {
      visible[visible.count - 1] = self.destination
    }
    return visible[0] == visible[visible.count - 1] && visible.count == 2 ? points : visible
  }

  /// 핀이 끝에서 이어지는 직선에 있을 때만 그 선 위의 가장 가까운 위치를 찾는다.
  ///
  /// - Parameters:
  ///   - pin: 출발 또는 도착 핀이다.
  ///   - points: 원본 보행 경로의 좌표다.
  ///   - step: 출발부터는 1, 도착부터는 -1로 탐색한다.
  /// - Returns: 남길 끝의 순번, 선분 위의 좌표와 해당 선분에서 이동한 비율이다.
  private static func displayEndpoint(
    _ pin: Coordinate,
    in points: [Coordinate],
    step: Int
  ) -> (index: Int, point: Coordinate, fraction: Double) {
    /// 탐색을 시작할 끝점의 순번이다.
    let first = step > 0 ? 0 : points.count - 1
    /// 반대편 끝점의 순번이다.
    let last = step > 0 ? points.count - 1 : 0
    /// 핀 위도에서 경도 1도에 해당하는 거리(미터)다.
    let scale = cos(pin.latitude * .pi / 180) * 111_320
    /// 첫 구간의 방향과 비교해 실제 우회로를 보존한다.
    var direction: (x: Double, y: Double)?
    /// 핀 방향으로 되짚어 가는 짧은 직선이 끝나면 다음 회전 지점까지만 보정한다.
    var boundary = first

    for index in stride(from: first, to: last, by: step) {
      /// 선분의 시작점이다.
      let a = points[index]
      /// 선분의 끝점이다.
      let b = points[index + step]
      /// 동쪽 변위(미터)다.
      let dx = (b.longitude - a.longitude) * scale
      /// 북쪽 변위(미터)다.
      let dy = (b.latitude - a.latitude) * 111_320
      /// 선분 길이(미터)다.
      let length = hypot(dx, dy)
      guard length > 0 else { break }

      if let direction {
        guard dx * direction.x + dy * direction.y > length * cos(.pi / 12) else { break }
      } else {
        direction = (dx / length, dy / length)
      }

      /// 시작점 기준 핀의 동쪽 위치(미터)다.
      let x = (pin.longitude - a.longitude) * scale
      /// 시작점 기준 핀의 북쪽 위치(미터)다.
      let y = (pin.latitude - a.latitude) * 111_320
      /// 핀을 선분 위로 수직으로 내렸을 때 선분 내 위치를 나타내는 비율이다.
      let t = (x * dx + y * dy) / (length * length)
      if t > 1 {
        if (index + step != last || points.count == 2),
          abs(x * dy - y * dx) / length <= 6,
          hypot(x - dx, y - dy) <= Self.maximumGap {
          boundary = index + step
        }
        continue
      }

      // 핀이 6미터 넘게 벗어나면 별도 보행로일 수 있어 원래 끝점을 유지한다.
      guard t >= 0, hypot(x - t * dx, y - t * dy) <= 6 else { break }

      if (1 - t) * length < 0.01 {
        return (index + step, b, 0)
      }

      /// 기존 보행로 위에서만 끝점을 옮긴다.
      let point = Coordinate(
        latitude: a.latitude + t * (b.latitude - a.latitude),
        longitude: a.longitude + t * (b.longitude - a.longitude)
      )

      return (index, point, t)
    }
    return (boundary, points[boundary], 0)
  }

  /// 이동 수단별로 핀과 실제 경로 사이에 표시할 보조선이다.
  ///
  /// 대중교통의 승하차 지점과 핀은 보행로 보정 범위보다 멀 수 있다.
  /// 보조선은 실제 경로의 거리, 소요 시간과 구간 안내에 포함하지 않는다.
  var connections: [[Coordinate]] {
    guard
      self.mode != .driving,
      let points = self.displayPoints,
      let first = points.first,
      let last = points.last
    else {
      return []
    }

    return [(self.origin, first), (last, self.destination)].compactMap { start, end in
      /// 핀과 표시 경로 끝 사이의 직선거리(미터)다.
      let gap = GeoMath.distanceMeters(from: start, to: end)
      guard
        gap > 0,
        self.mode == .transit || gap <= Self.maximumGap
      else {
        return nil
      }

      return [start, end]
    }
  }

  /// 지도에 독립적으로 등록하고 복원하는 보행 실선 또는 핀 연결 점선이다.
  struct Line: Equatable, Sendable {
    /// 경로 레이어에서 선을 찾는 식별자다.
    let id: String
    /// 지도에 순서대로 그릴 좌표다.
    let points: [Coordinate]
    /// 보행로와 핀 사이의 점선인지 나타낸다.
    let isConnection: Bool

    /// 등록되지 않은 선은 추가하고 숨겨진 선은 다시 표시한다.
    ///
    /// - Parameters:
    ///   - visible: 등록된 선의 표시 여부다. 미등록 상태면 nil이다.
    ///   - add: 선을 새로 등록하는 작업이다.
    ///   - show: 이미 등록된 선을 표시하는 작업이다.
    func restore(visible: Bool?, add: () -> Void, show: () -> Void) {
      switch visible {
      case nil:
        add()
      case false:
        show()
      case true:
        break
      }
    }
  }

  /// 미리보기와 안내 지도에 표시해야 하는 모든 선이다.
  var lines: [Line] {
    guard
      let points = self.displayPoints
    else {
      return []
    }

    /// 실선이 없는 짧은 경로에서도 각 보조선을 개별적으로 관리한다.
    var lines = self.connections.enumerated().map { index, pair in
      Line(id: "walkingConnection" + String(index), points: pair, isConnection: true)
    }

    if points.count >= 2 {
      lines.append(Line(id: "walkingRoute", points: points, isConnection: false))
    }
    return lines
  }
}
