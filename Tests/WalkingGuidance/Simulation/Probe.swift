import UIKit

/// 시뮬레이터의 위치 이벤트를 앱과 같은 추적기 및 진행률 계산기로 검사한다.
@main
final class Probe: UIResponder {
  /// 실제 Core Location 이벤트를 수신하는 앱의 추적기다.
  private let tracker = WalkingLocationTracker()
  /// GPX의 이탈 구간을 제외한 기준 경로에 대한 진행 상태다.
  private var progress: WalkingRouteProgress?
  /// 기본 모의 경로에서만 지정된 회전과 이탈 순서를 확인한다.
  private var checksDetour = false
  /// 검사 앱의 샌드박스 안에만 저장하는 기록기다.
  private let log = WalkingDebugRecorder(
    url: URL.documentsDirectory.appendingPathComponent("WalkingDebug.csv")
  )

  /// 재생 도중 관찰한 순서대로 중복 없이 상태를 기록한다.
  private var events = ["준비"]
}

/// 시뮬레이션 앱을 시작하고 위치 기록을 재생한다.
extension Probe: UIApplicationDelegate {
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
    guard
      let url = Bundle.main.url(forResource: "route", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let source = try? JSONDecoder().decode(ReplayRoute.self, from: data)
    else {
      return false
    }

    self.checksDetour = source.distance == 0
    self.progress = WalkingRouteProgress(
      route: source.route,
      destination: source.destination,
      origin: source.origin
    )
    self.log.start()
    guard
      self.log.isRecording
    else {
      return false
    }

    self.tracker.start { [weak self] result in
      guard let self else { return }

      switch result {
      case let .success(fix):
        self.receive(fix)
      case let .failure(error):
        self.progress?.interruptArrivalCheck()
        if let progress = self.progress {
          self.log.receive(.failure(error), progress: progress)
        }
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

    self.log.receive(.success(fix), progress: progress)
    if let error = self.log.errorMessage {
      self.report(error)
      return
    }
    if self.checksDetour {
      self.checkSequence(progress)
    } else if progress.hasArrived && progress.remainingMeters == 0 {
      self.events.append("도착")
    }
    if progress.hasArrived {
      self.tracker.stop()
    }
    self.report("남은 거리 \(progress.remainingMeters)m, 오차 \(fix.accuracy)m")
  }

  /// 이탈 시나리오의 단계가 순서대로 관측됐는지 확인한다.
  ///
  /// - Parameter progress: 최근 위치를 반영한 안내 상태다.
  private func checkSequence(_ progress: WalkingRouteProgress) {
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
    default:
      break
    }
  }

  /// 좌표를 제외한 검사 상태를 실행 스크립트에 전달한다.
  ///
  /// - Parameter status: 최근 측정 상태나 오류 문구다.
  private func report(_ status: String) {
    /// 검사 앱의 전용 결과 파일이다.
    let url = URL.documentsDirectory.appendingPathComponent("progress.txt")
    /// 순서 검증을 위한 상태 목록과 마지막 측정 결과다.
    let text = self.events.joined(separator: " → ") + "\n" + status + "\n"
    // 검사 결과 보고에 실패해도 위치 수신은 계속한다.
    try? text.write(to: url, atomically: true, encoding: .utf8)
  }
}
