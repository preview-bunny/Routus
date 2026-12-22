#if DEBUG && (targetEnvironment(simulator) || os(macOS))
import Foundation

/// 안내에 쓰는 보행선과 도착 연결선을 따라 테스트 좌표를 만든다.
struct WalkingSimulation {
  /// 1초마다 이동할 거리와 모의 GPS에 표시할 속도(m/s)다.
  static let speed = 5.0

  /// 재생할 경로의 좌표다.
  private let points: [Coordinate]

  /// 현재 구간의 시작점 순번이다.
  private var index = 0
  /// 현재 구간에서 이동한 거리(미터)다.
  private var distance = 0.0

  /// 현재 경로 위의 가상 위치다.
  private(set) var position: Coordinate
  /// 이탈 시 복귀 지점을 유지하며 표시하는 좌표다.
  private(set) var deviation: Coordinate?

  /// 자동 이동을 실행하는지 나타낸다.
  var isPlaying = false
  /// 마지막 구간까지 이동했는지 나타낸다.
  var atEnd: Bool { self.index == self.points.count - 1 }

  /// 길이가 있는 경로의 첫 위치에서 시작한다.
  ///
  /// - Parameter points: 진행률 계산에 사용한 좌표 목록이다.
  init?(points: [Coordinate]) {
    guard let first = points.first, points.contains(where: { $0 != first }) else { return nil }

    self.points = points
    self.position = first
  }

  /// 짧은 구간과 중복 좌표를 건너뛰고 남은 거리를 다음 구간에 적용한다.
  ///
  /// - Parameter meters: 이번에 이동할 거리(미터)다.
  mutating func advance(_ meters: Double) {
    guard self.deviation == nil else { return }

    self.distance += meters
    while self.index + 1 < self.points.count {
      /// 현재 구간의 시작점이다.
      let start = self.points[self.index]
      /// 현재 구간의 끝점이다.
      let end = self.points[self.index + 1]
      /// 현재 구간의 실제 길이(미터)다.
      let length = GeoMath.distanceMeters(from: start, to: end)
      if self.distance < length {
        /// 현재 구간에서 이동한 비율이다.
        let ratio = self.distance / length
        self.position = Coordinate(
          latitude: start.latitude + (end.latitude - start.latitude) * ratio,
          longitude: start.longitude + (end.longitude - start.longitude) * ratio
        )
        return
      }
      self.distance -= length
      self.index += 1
      self.position = end
    }
  }

  /// 주변 도로에도 걸리지 않는 이탈 위치를 찾거나 원래 지점으로 복귀한다.
  ///
  /// - Parameter progress: 실제 이탈 기준을 적용할 현재 진행 상태다.
  mutating func toggleDeviation(using progress: WalkingRouteProgress) {
    if self.deviation != nil {
      self.deviation = nil
      return
    }
    /// 주변 도로가 밀집한 경우에도 경로 전체를 벗어나는 거리까지 탐색한다.
    var radius = 70.0
    while radius < 100_000 {
      for angle in 0..<8 {
        /// 동서남북과 대각선 방향의 각도(라디안)다.
        let radians = Double(angle) * .pi / 4
        /// 현재 위도에서 경도 1도의 길이(미터)다.
        let scale = 111_320 * cos(self.position.latitude * .pi / 180)

        /// 실제 경로의 모든 구간으로부터 떨어져 있는지 검사할 좌표다.
        let point = Coordinate(
          latitude: self.position.latitude + radius * cos(radians) / 111_320,
          longitude: self.position.longitude + radius * sin(radians) / scale
        )

        /// 원래 안내 상태에 영향을 주지 않고 이탈 여부를 확인한다.
        var probe = progress
        probe.update(at: point, accuracy: 5, date: Date())
        if probe.isOffRoute {
          self.deviation = point
          return
        }
      }
      radius *= 2
    }
  }

  /// 마지막 구간으로 이동해 기존 도착 판정이 연속 측정을 확인하도록 한다.
  mutating func approachDestination() {
    self.deviation = nil
    self.index = self.points.count - 1
    self.position = self.points[self.index]
    self.distance = 0
    self.isPlaying = true
  }
}
#endif
