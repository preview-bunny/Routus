import Foundation

/// 경로를 따라 도달할 다음 동작과 그 지점까지 걸을 거리다.
struct WalkingInstruction: Equatable {
  /// 경로에서 동작을 수행할 좌표 순번이다.
  let index: Int
  /// 화면에 표시할 진행 방향이다.
  let direction: Direction
  /// 다음 동작 전에 걸을 거리(미터)다.
  let meters: Int
  /// 횡단보도나 출구 등 제공자가 알려 준 세부 동작이다.
  let detail: String?

  /// 이동하는 사람을 기준으로 분류한 진행 방향이다.
  enum Direction: String {
    /// 길을 따라 앞으로 이동한다.
    case straight = "직진"
    /// 왼쪽으로 방향을 바꾼다.
    case left = "좌회전"
    /// 오른쪽으로 방향을 바꾼다.
    case right = "우회전"
    /// 반대 방향으로 돌아간다.
    case reverse = "유턴"
    /// 목적지까지 남은 구간이다.
    case destination = "목적지"

    /// 제공자의 안내 문구에서 회전 또는 직진 동작을 찾는다.
    ///
    /// - Parameter guidance: 지명이나 이동 거리를 포함할 수 있는 구간 설명이다.
    init?(guidance: String) {
      if guidance.contains("좌회전") {
        self = .left
      } else if guidance.contains("우회전") {
        self = .right
      } else if guidance.contains("유턴") || guidance.localizedCaseInsensitiveContains("U턴") {
        self = .reverse
      } else if guidance.contains("직진") {
        self = .straight
      } else {
        return nil
      }
    }
  }

  /// 현재 위치 또는 직전 안내 지점부터의 이동을 설명한다.
  var title: String {
    if self.direction == .destination {
      return self.meters == 0 ? "목적지 부근" : "\(self.meters)m 직진 후 도착"
    }
    if self.direction == .straight {
      return self.meters == 0 ? "직진" : "\(self.meters)m 직진"
    }
    return self.meters == 0
      ? "지금 \(self.direction.rawValue)"
      : "\(self.meters)m 직진 후 \(self.direction.rawValue)"
  }
}

/// 구간 시작점의 안내 문구와 경로의 방향 변화를 한 번만 분석한다.
struct WalkingInstructions {
  /// 안내 지점과 경로를 따라 측정한 위치다.
  private struct Step {
    /// 경로상 좌표 순번이다.
    let index: Int
    /// 출발점부터의 누적 거리(미터)다.
    let distance: Double
    /// 안내 동작이다.
    let direction: WalkingInstruction.Direction
    /// 해당 지점에서 참고할 안내 문구다.
    let detail: String?
  }

  /// 출발지에서 목적지까지의 안내 순서다.
  private var steps: [Step] = []
  /// 경로 제공자의 거리에 맞춘 총 거리(미터)다.
  let total: Double
  /// 첫 구간의 역 출구나 횡단보도 설명이다.
  private var departureNote: String?
  /// 이미 통과한 회전 지점이 작은 위치 오차로 다시 나오지 않도록 보관하는 거리다.
  private var passed = 0.0

  /// 구간의 길이와 회전 방향을 계산하고 마지막에 목적지를 추가한다.
  ///
  /// - Parameters:
  ///   - route: 좌표와 단계별 안내가 있는 경로다.
  ///   - hasDeparture: 첫 구간이 출발 핀과 도로를 연결하는 점선인지 나타낸다.
  ///   - hasApproach: 마지막 구간이 도착 핀 연결용이고 회전 안내 대상에서 제외되는지 나타낸다.
  init(route: WalkingRoute, hasDeparture: Bool = false, hasApproach: Bool = false) {
    /// 경로를 구성하는 좌표다.
    let points = route.coordinates
    /// 각 좌표까지의 누적 거리(미터)다.
    var lengths = [0.0]
    for (a, b) in zip(points, points.dropFirst()) {
      /// 구간의 동서 길이(미터)다.
      let east = (b.longitude - a.longitude) * 111_320 * cos(a.latitude * .pi / 180)
      /// 구간의 남북 길이(미터)다.
      let north = (b.latitude - a.latitude) * 111_320
      lengths.append((lengths.last ?? 0) + hypot(east, north))
    }
    /// 위경도로 계산한 전체 거리(미터)다.
    let measured = lengths.last ?? 0
    self.total = route.distanceMeters > 0 ? Double(route.distanceMeters) : measured
    guard measured > 0 else { return }

    /// 출발 점선의 방향으로 첫 교차로의 회전 안내를 만들지 않는다.
    let roadStart = hasDeparture ? 1 : 0
    /// 도착 핀 연결선은 보행로의 회전 방향을 판단할 때 사용하지 않는다.
    let roadEnd = points.count - (hasApproach ? 2 : 1)
    for i in roadStart..<roadEnd {
      /// 카카오가 제공한 현재 지점의 안내다.
      let text = route.guidanceByIndex[i]?.trimmingCharacters(in: .whitespacesAndNewlines)
      /// 짧은 흔들림을 걸러내도록 앞뒤에서 최소 7미터 떨어진 점을 찾는다.
      var before = i
      while before > roadStart && lengths[i] - lengths[before] < 7 {
        before -= 1
      }
      /// 진행 방향을 계산할 다음 좌표 순번이다.
      var after = i
      while after < roadEnd && lengths[after] - lengths[i] < 7 {
        after += 1
      }

      /// 진입 방향에서 나가는 방향으로 도는 각도(라디안)다.
      let change = points[i].bearing(to: points[after]) - points[before].bearing(to: points[i])
      /// 오른쪽이 양수인 회전각(도)이다.
      let angle = atan2(sin(change), cos(change)) * 180 / .pi
      /// 구간 안내의 명시적인 회전을 우선한다.
      let direction: WalkingInstruction.Direction
      if let text, let action = WalkingInstruction.Direction(guidance: text) {
        direction = action
      } else if i > roadStart && abs(angle) >= 45,
        lengths[i] - lengths[roadStart] >= 5, measured - lengths[i] >= 5 {
        direction = abs(angle) > 155 ? .reverse : (angle > 0 ? .right : .left)
      } else if let text, !text.isEmpty, !text.contains("출발") {
        direction = .straight
      } else {
        continue
      }
      /// 제공자의 경로 거리에 맞춘 안내 지점이다.
      let distance = lengths[i] / measured * self.total
      if let previous = self.steps.last, distance - previous.distance < 9,
        previous.direction == direction {
        if previous.detail != nil || text == nil {
          continue
        }
        self.steps.removeLast()
      }
      if i == roadStart && direction == .straight {
        self.departureNote = text
        continue
      }
      self.steps.append(Step(index: i, distance: distance, direction: direction, detail: text))
    }
    self.steps.append(
      Step(index: points.count - 1, distance: self.total, direction: .destination, detail: nil)
    )
  }

  /// 지난 동작은 제외하고 첫 행은 현재 위치, 이후 행은 직전 지점에서 거리를 잰다.
  ///
  /// - Parameter fraction: 전체 경로 중 남은 거리 비율이다.
  /// - Returns: 지금부터 목적지까지 순서대로 수행할 안내다.
  mutating func remaining(fraction: Double) -> [WalkingInstruction] {
    /// 현재 위치까지 경로를 따라온 거리(미터)다.
    let traveled = self.total * (1 - fraction)
    if traveled < self.passed - 15 {
      self.passed = traveled
    }
    self.passed = max(self.passed, traveled)
    /// 각 구간 거리의 시작 위치다.
    var previous = traveled
    return self.steps.compactMap { step in
      guard
        step.direction == .destination || step.distance + 3 >= self.passed
      else {
        return nil
      }

      defer { previous = max(previous, step.distance) }
      return WalkingInstruction(
        index: step.index,
        direction: step.direction,
        meters: max(0, Int((step.distance - previous).rounded())),
        detail: step.detail ?? (step.index == self.steps.first?.index ? self.departureNote : nil)
      )
    }
  }
}

/// 도보 경로와 지도의 진행 방향을 같은 기준으로 계산한다.
extension Coordinate {
  /// 가까운 두 지점 사이의 방위각을 구한다.
  ///
  /// - Parameter destination: 바라볼 목적지다.
  /// - Returns: 북쪽에서 시계 방향으로 잰 각도(라디안)다.
  nonisolated func bearing(to destination: Coordinate) -> Double {
    /// 경도 차이에 위도에 따른 축척을 반영한다.
    let east = (destination.longitude - self.longitude) * cos(self.latitude * .pi / 180)
    return atan2(east, destination.latitude - self.latitude)
  }
}
