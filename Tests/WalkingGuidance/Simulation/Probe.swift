import UIKit

/// 시뮬레이터의 위치 이벤트를 앱과 같은 추적기 및 진행률 계산기로 검사한다.
@main
final class Probe: UIResponder, UIApplicationDelegate {
  /// 실제 Core Location 이벤트를 수신하는 앱의 추적기다.
  private let tracker = WalkingLocationTracker()
  /// GPX의 이탈 구간을 제외한 기준 경로에 대한 진행 상태다.
  private var progress: WalkingRouteProgress?
  /// 재생 도중 관찰한 순서대로 중복 없이 상태를 기록한다.
  private var events = ["준비"]

  /// 기준 경로를 읽고 시뮬레이터의 위치를 받기 시작한다.
  ///
  /// - Parameters:
  ///   - application: 검사용 앱이다.
  ///   - launchOptions: 앱 시작 시 전달된 옵션이다.
  /// - Returns: 경로 준비에 성공하면 참이다.
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    guard let url = Bundle.main.url(forResource: "route", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let points = try? JSONDecoder().decode([Coordinate].self, from: data),
      let destination = points.last else { return false }
    /// 거리는 기준 경로의 좌표로 계산한다.
    let route = WalkingRoute(
      coordinates: points,
      distanceMeters: 0,
      expectedTravelTimeSeconds: 270
    )
    self.progress = WalkingRouteProgress(route: route, destination: destination)
    self.tracker.start { [weak self] result in
      guard let self else { return }
      switch result {
      case let .success(fix):
        self.receive(fix)
      case let .failure(error):
        self.report(error.userMessage)
      }
    }
    self.report("수신 대기")
    return true
  }

  /// 현재 상태가 기대한 순서에 해당할 때만 다음 단계로 넘어간다.
  ///
  /// - Parameter fix: 시뮬레이터가 전달한 위치와 측정 정보다.
  private func receive(_ fix: WalkingFix) {
    self.progress?.update(at: fix.coordinate, accuracy: fix.accuracy, date: fix.date)
    guard let progress = self.progress else { return }
    /// 다음 회전 또는 도착 안내의 종류다.
    let next = progress.upcoming.first?.direction
    switch self.events.last {
    case "준비" where next == .left && !progress.isOffRoute:
      self.events.append("좌회전 안내")
    case "좌회전 안내" where next == .right && !progress.isOffRoute:
      self.events.append("우회전 안내")
    case "우회전 안내" where progress.isOffRoute:
      self.events.append("이탈")
    case "이탈" where !progress.isOffRoute:
      self.events.append("복귀")
    case "복귀" where next == .destination && !progress.isOffRoute:
      self.events.append("마지막 직진")
    case "마지막 직진" where progress.hasArrived && progress.remainingMeters == 0:
      self.events.append("도착")
      self.tracker.stop()
    default:
      break
    }
    self.report("남은 거리 \(progress.remainingMeters)m, 오차 \(fix.accuracy)m")
  }

  /// 좌표를 제외한 검사 상태를 실행 스크립트에 전달한다.
  ///
  /// - Parameter status: 최근 측정 상태나 오류 문구다.
  private func report(_ status: String) {
    /// 검사 앱의 전용 결과 파일이다.
    let url = URL.documentsDirectory.appendingPathComponent("progress.txt")
    /// 순서 검증을 위한 상태 목록과 마지막 측정 결과다.
    let text = self.events.joined(separator: " → ") + "\n" + status + "\n"
    try? text.write(to: url, atomically: true, encoding: .utf8)
  }
}
