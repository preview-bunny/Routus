import Foundation

/// 도보 경로에서 현재 위치와 가장 가까운 구간을 찾아 남은 거리와 시간을 추정한다.
struct WalkingRouteProgress {
  /// 위경도를 미터로 변환할 때 경계값에 생기는 부동소수점 오차 허용치(미터)다.
  private static let distanceTolerance = 0.000001

  /// 도착 판정에 허용하는 GPS 수평 오차(미터)다.
  static let arrivalAccuracyLimit = 10.0
  /// 실제 목적지까지의 최대 도착 인정 거리(미터)다.
  static let arrivalRadius = 10.0

  /// 도보 경로와 도착 판정에 쓰는 실제 목적지다.
  private let route: WalkingRoute
  /// 경로 끝점과 다를 수 있는 장소의 좌표다.
  private let destination: Coordinate
  /// 목적지 근처에서 처음으로 정확한 위치를 받은 시각이다.
  private var nearSince: Date?
  /// 경로 전체에서 남은 길이의 비율이다.
  private var fraction = 1.0

  #if DEBUG
  /// 마지막 유효 위치와 가장 가까운 경로 구간의 거리(미터)다.
  private(set) var routeOffset: Double?
  /// 마지막 유효 위치와 실제 장소 사이 직선거리(미터)다.
  private(set) var destinationDistance: Double?
  /// 가상 보행에서 실제 안내와 같은 구간을 사용하는 좌표 목록이다.
  var simulationPoints: [Coordinate] { self.route.coordinates }
  /// 전체 경로 중 지나온 비율(0~100%)이다.
  var completedPercent: Int {
    return Int(((1 - self.fraction) * 100).rounded())
  }
  /// 도착 조건을 처음 만족한 뒤 다음 측정을 기다리는지 나타낸다.
  var isConfirmingArrival: Bool {
    self.nearSince != nil && !self.hasArrived
  }
  #endif

  /// 방향 전환을 계산하고 지나간 지점을 기억한다.
  private var instructions: WalkingInstructions
  /// 현재 위치부터 도착까지의 안내 목록이다.
  private(set) var upcoming: [WalkingInstruction]

  /// 도착을 확인한 뒤에는 추가 위치를 반영하지 않는다.
  private(set) var hasArrived = false
  /// 경로에서 멀어져 진행률을 갱신할 수 없는 상태다.
  private(set) var isOffRoute = false

  /// 경로 제공자의 거리와 시간에 같은 잔여 비율을 적용한다.
  var remainingMeters: Int {
    return Int((self.instructions.total * self.fraction).rounded())
  }

  /// 남은 경로의 예상 소요 시간(초)이다.
  var remainingSeconds: Int {
    return Int((Double(self.route.expectedTravelTimeSeconds) * self.fraction).rounded())
  }

  /// 전체 경로를 출발 전 상태로 준비한다.
  ///
  /// - Parameters:
  ///   - route: 조회한 도보 경로다.
  ///   - destination: 실제 목적지 좌표다.
  ///   - origin: 화면에 표시한 출발 핀이다. 생략하면 원본 경로를 사용한다.
  init(route: WalkingRoute, destination: Coordinate, origin: Coordinate? = nil) {
    self.destination = destination

    /// 화면에서 잘린 도로를 다시 진행률 계산에 포함하지 않는다.
    let path = MapRoutePath(
      origin: origin ?? route.coordinates.first ?? destination,
      destination: destination,
      points: route.coordinates
    )

    /// 원본은 지도와 경로 상세에 유지하고 위치 투영에만 별도 좌표를 쓴다.
    var points = route.coordinates
    /// 표시선에 대응하는 원본 안내 문구다.
    var guidance = route.guidanceByIndex
    /// 핀까지의 보조선에는 새 회전 지시를 생성하지 않는다.
    var hasApproach = false
    if origin != nil, let line = path.displayPoints, line.count >= 2, line != route.coordinates {
      points = line
      guidance = [:]
      /// 남아 있는 도로 지점에만 기존 안내 문구를 순서대로 연결한다.
      var cursor = 0
      for (index, point) in line.enumerated() {
        guard let match = route.coordinates[cursor...].firstIndex(of: point) else { continue }

        guidance[index] = route.guidanceByIndex[match]
        cursor = match + 1
      }
    }
    /// 지도에서 허용한 점선만 이동과 이탈 판정에 포함한다.
    let connections = origin == nil ? [] : path.connections
    /// 출발 핀을 추가하면 기존 도로 안내의 순번도 한 칸씩 이동한다.
    var hasDeparture = false
    if let origin, let first = points.first, connections.contains([origin, first]) {
      points.insert(origin, at: 0)
      guidance = Dictionary(uniqueKeysWithValues: guidance.map { ($0.key + 1, $0.value) })
      hasDeparture = true
    }
    if let last = points.last, connections.contains([last, destination]) {
      points.append(destination)
      hasApproach = true
    }
    self.route = WalkingRoute(
      coordinates: points,
      distanceMeters: route.distanceMeters,
      expectedTravelTimeSeconds: route.expectedTravelTimeSeconds,
      guidanceByIndex: guidance
    )
    self.instructions = WalkingInstructions(
      route: self.route,
      hasDeparture: hasDeparture,
      hasApproach: hasApproach
    )
    self.upcoming = self.instructions.remaining(fraction: 1)
  }

  /// 위치 수신이 중단되면 진행률은 보존하고 도착 확인 시간만 다시 잰다.
  mutating func interruptArrivalCheck() {
    self.nearSince = nil
  }

  /// GPS 오차가 큰 좌표는 제외하고 서로 다른 시점에 두 번 이상 도착을 확인한다.
  ///
  /// - Parameters:
  ///   - coordinate: 현재 위치다.
  ///   - accuracy: 수평 오차 반경(미터)이다.
  ///   - date: 위치를 측정한 시각이다.
  mutating func update(at coordinate: Coordinate, accuracy: Double, date: Date) {
    guard !self.hasArrived else { return }
    guard
      (0...30).contains(accuracy)
    else {
      self.nearSince = nil
      return
    }

    /// 현재 위치 위도에서 경도 1도를 미터로 환산한 값이다.
    let scale = 111_320 * cos(coordinate.latitude * .pi / 180)
    /// 현재 위치를 원점으로 하는 동서·남북 거리(미터)를 구한다.
    ///
    /// - Parameter point: 지도 위의 좌표다.
    /// - Returns: 동쪽과 북쪽으로 떨어진 거리(미터)다.
    func offset(_ point: Coordinate) -> (x: Double, y: Double) {
      return ((point.longitude - coordinate.longitude) * scale,
              (point.latitude - coordinate.latitude) * 111_320)
    }

    /// 지금까지 살펴본 경로의 누적 길이(미터)다.
    var length = 0.0
    /// 사용자와 경로 사이에서 가장 짧은 거리(미터)다.
    var nearest = Double.infinity
    /// 출발지부터 가장 가까운 지점까지 경로를 따라간 길이(미터)다.
    var traveled = 0.0
    /// 경로의 인접한 두 좌표를 한 구간으로 계산한다.
    let points = self.route.coordinates
    for (start, finish) in zip(points, points.dropFirst()) {
      /// 구간 시작점의 상대 위치다.
      let a = offset(start)
      /// 구간 끝점의 상대 위치다.
      let b = offset(finish)
      /// 구간의 동서 길이(미터)다.
      let dx = b.x - a.x
      /// 구간의 남북 길이(미터)다.
      let dy = b.y - a.y
      /// 중복 좌표를 제외하기 위한 구간 길이(미터)다.
      let span = hypot(dx, dy)
      guard span > 0 else { continue }

      /// 현재 위치를 선분 위에 수직으로 내린 지점의 구간 내 비율이다.
      let t = min(1, max(0, -(a.x * dx + a.y * dy) / (span * span)))
      /// 현재 위치와 해당 지점 사이 거리(미터)다.
      let distance = hypot(a.x + t * dx, a.y + t * dy)
      if distance < nearest {
        nearest = distance
        traveled = length + span * t
      }
      length += span
    }
    guard length > 0 else { return }

    self.isOffRoute = nearest > 50 + Self.distanceTolerance
    if !self.isOffRoute {
      self.fraction = max(0, 1 - traveled / length)
      self.upcoming = self.instructions.remaining(fraction: self.fraction)
    }

    #if DEBUG
    self.routeOffset = nearest
    /// 기록에 필요한 목적지의 상대 위치(미터)다.
    let destinationOffset = offset(self.destination)
    self.destinationDistance = hypot(destinationOffset.x, destinationOffset.y)
    #endif

    /// 현재 위치에서 목적지까지의 변위다.
    let end = offset(self.destination)
    if accuracy <= Self.arrivalAccuracyLimit, !self.isOffRoute,
      hypot(end.x, end.y) <= Self.arrivalRadius + Self.distanceTolerance,
      self.remainingMeters <= 40, self.upcoming.first?.direction == .destination {
      /// 직전까지 목적지 근처에서 연속으로 측정한 시간(초)이다.
      let elapsed = date.timeIntervalSince(self.nearSince ?? date)
      if (2...15).contains(elapsed) {
        self.hasArrived = true
        self.upcoming = []
        self.fraction = 0
        self.isOffRoute = false
        return
      }
      if self.nearSince == nil || elapsed > 15 {
        self.nearSince = date
      }
    } else {
      self.nearSince = nil
    }
  }
}
