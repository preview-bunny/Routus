#if DEBUG
import Foundation

/// 위치 좌표나 장소명 없이 안내 판정과 측정 품질만 보관한다.
final class WalkingDebugRecorder {
  /// 데이터 열 순서와 측정 단위다.
  private static let header = [
    "utc", "event", "accuracy_m", "speed_mps", "offset_m", "destination_m",
    "remaining_m", "remaining_s", "route", "arrival", "next"
  ]

  /// 마지막 기록을 공유할 때 사용하는 기기 내부 파일이다.
  let url: URL
  /// 사용자가 시작한 기록에만 열어 두는 파일이다.
  private var file: FileHandle?
  /// 기존 기록의 유무다. 새 기록으로 덮어쓰지 않는다.
  private(set) var hasLog: Bool
  /// 기록 중 파일 접근에 실패한 경우 표시할 메시지다.
  private(set) var errorMessage: String?
  /// 현재 센서와 안내 정보를 표시할 패널 문구다.
  private(set) var summary = "위치 수신 대기"
  /// 패널을 접은 상태에서도 보이는 한 줄 현황이다.
  private(set) var brief = "GPS"
  /// 파일 저장 여부와 독립적으로 센서 또는 모의 위치를 받은 시각이다.
  private(set) var lastReceived: Date?
  /// 이번 기록에서 저장한 측정과 오류의 수다.
  private(set) var count = 0

  /// 현재 측정값을 파일에 기록하는 상태다.
  var isRecording: Bool {
    self.file != nil
  }

  /// 기존 기록을 확인하되 사용자가 시작하기 전에는 파일을 만들지 않는다.
  ///
  /// - Parameter url: 공유할 CSV 파일 경로다. 기본 위치는 앱의 캐시 폴더다.
  init(url: URL = URL.cachesDirectory.appendingPathComponent("WalkingDebug.csv")) {
    self.url = url
    self.hasLog = FileManager.default.fileExists(atPath: url.path)
  }

  /// 빈 기록을 만들고 표 계산 앱에서 한글을 읽도록 UTF-8 표시와 열 이름을 쓴다.
  ///
  /// - Parameter date: 실제 기록 또는 모의 보행의 시작 시각이다.
  func start(at date: Date = Date()) {
    guard !self.isRecording, !self.hasLog else { return }

    do {
      /// 첫 줄에만 붙이는 UTF-8 표시와 열 이름이다.
      let header = "\u{FEFF}" + Self.header.joined(separator: ",") + "\r\n"
      try Data(header.utf8).write(to: self.url, options: .withoutOverwriting)
      self.hasLog = true
      self.file = try FileHandle(forWritingTo: self.url)
      try self.file?.seekToEnd()
      self.count = 0
      self.errorMessage = nil
      self.write(event: "시작", date: date)
    } catch {
      self.fail()
    }
  }

  /// 기록을 마치고 공유할 수 있도록 파일을 닫는다.
  ///
  /// - Parameter date: 실제 기록 또는 모의 보행의 종료 시각이다.
  func stop(at date: Date = Date()) {
    guard self.isRecording else { return }

    self.write(event: "종료", date: date)

    do {
      try self.file?.close()
      self.file = nil
    } catch {
      self.fail()
    }
  }

  /// 사용자가 삭제를 확인한 마지막 기록만 지운다.
  func deleteLog() {
    guard !self.isRecording, self.hasLog else { return }

    do {
      if FileManager.default.fileExists(atPath: self.url.path) {
        try FileManager.default.removeItem(at: self.url)
      }
      self.hasLog = false
      self.count = 0
      self.errorMessage = nil
    } catch {
      self.errorMessage = "기록을 삭제하지 못했습니다."
    }
  }

  /// 안내가 끝나거나 새 경로로 바뀌면 기록은 남기고 화면의 이전 측정값을 지운다.
  func reset() {
    self.stop()
    self.summary = "위치 수신 대기"
    self.brief = "GPS"
    self.lastReceived = nil
  }

  /// 지도 탭이나 앱을 떠나 위치 수신이 멈춘 구간을 구분한다.
  func pause() {
    self.summary = "위치 수신 일시 정지"
    self.brief = "일시 정지"
    self.write(event: "일시 정지", date: Date())
  }

  /// 실제 안내 계산이 끝난 뒤 한 번만 화면과 파일을 갱신한다.
  ///
  /// - Parameters:
  ///   - result: 추적기가 전달한 위치 측정 또는 수신 오류다.
  ///   - progress: 같은 측정값을 반영한 안내 상태다.
  func receive(_ result: Result<WalkingFix, LocationError>, progress: WalkingRouteProgress) {
    switch result {
    case let .failure(error):
      self.summary = error.userMessage
      self.brief = "수신 오류"
      self.write(event: error.userMessage, date: Date())
    case let .success(fix):
      self.lastReceived = Date()
      /// 좌표를 제외한 측정값이며 속도 미측정은 빈칸이다.
      let quality = [Self.number(fix.accuracy), Self.number(fix.speed)]
      /// 화면에는 미측정과 정지를 구별해서 표시한다.
      let speed = quality[1].isEmpty ? "—" : quality[1] + "m/s"
      /// 수평 오차와 속도를 한 줄에 표시한다.
      let sensor = "오차 \(quality[0])m  ·  속도 \(speed)"
      guard
        (0...30).contains(fix.accuracy)
      else {
        self.summary = sensor + "\n위치 부정확 · 진행률 보류"
        self.brief = "부정확 · \(quality[0])m"
        self.write(event: "위치 부정확", date: fix.date, fields: quality)
        return
      }

      /// 실제 경로 계산에 사용한 거리와 판정 결과다.
      let offset = Self.number(progress.routeOffset)
      /// 목적지 핀까지 직선거리(미터)다.
      let distance = Self.number(progress.destinationDistance)
      /// 이탈 중에는 마지막으로 계산한 잔여 값임을 구분한다.
      let state = progress.isOffRoute ? "이탈" : "정상"
      /// 도착 후보와 최종 도착을 구별한다.
      let arrival = progress.hasArrived ? "도착" : (progress.isConfirmingArrival ? "확인 중" : "미도착")
      /// 지명과 세부 문구를 제외한 다음 방향이다.
      let next = progress.upcoming.first?.direction.rawValue ?? ""
      /// 경로 위에서 남은 거리(미터)와 시간(초)이다.
      let remaining = [String(progress.remainingMeters), String(progress.remainingSeconds)]

      /// 접은 패널과 펼친 패널 첫 줄에 보여 줄 현재 상태다.
      let status = progress.hasArrived ? "도착"
        : (progress.isConfirmingArrival ? "도착 확인 중" : state)

      self.brief = "\(status) · \(remaining[0])m"
      self.summary = [
        "\(status) · 진행 \(progress.completedPercent)%",
        sensor,
        "경로 이격 \(offset)m  ·  직선 \(distance)m",
        "잔여 \(remaining[0])m  ·  \(remaining[1])초" + (progress.isOffRoute ? " (이전)" : ""),
        "GPS 수신  ·  \(state)  ·  \(arrival)  \(next)",
        "도착 기준 ≤\(Int(WalkingRouteProgress.arrivalAccuracyLimit))m 오차"
          + " · 직선 ≤\(Int(WalkingRouteProgress.arrivalRadius))m",
        "잔여 ≤40m · 마지막 구간 · 2~15초"
      ].joined(separator: "\n")
      self.write(
        event: "측정",
        date: fix.date,
        fields: quality + [offset, distance] + remaining + [state, arrival, next]
      )
      if progress.hasArrived {
        self.stop(at: fix.date)
      }
    }
  }

  /// 소수 구분자에 쉼표가 들어가지 않도록 한 자리로 표시한다.
  ///
  /// - Parameter value: 거리(미터) 또는 속도(미터/초)다.
  /// - Returns: 측정값이 없으면 빈 문자열이다.
  private static func number(_ value: Double?) -> String {
    guard let value, value.isFinite, value >= 0 else { return "" }

    return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  /// 고정된 문구와 숫자만 사용하고 미측정 열은 비워 둔다.
  ///
  /// - Parameters:
  ///   - event: 위치 수신 상태 또는 기록 제어 동작이다.
  ///   - date: 측정 또는 상태 변경 시각이다.
  ///   - fields: 좌표를 제외한 수치와 판정 결과다.
  private func write(event: String, date: Date, fields: [String] = []) {
    guard let file = self.file else { return }

    /// UTC 측정 시각과 이벤트를 포함한 한 행이다.
    var row = [date.ISO8601Format(.init(includingFractionalSeconds: true)), event]
    row += fields
    row += Array(repeating: "", count: Self.header.count - row.count)

    do {
      try file.write(contentsOf: Data((row.joined(separator: ",") + "\r\n").utf8))
      if event != "시작" && event != "종료" {
        self.count += 1
      }
    } catch {
      self.fail()
    }
  }

  /// 저장 오류 시 기록을 중지하고 기존 데이터는 유지한다.
  private func fail() {
    // 기록을 끝내는 단계라 닫기에 실패해도 다시 쓰지 않는다.
    try? self.file?.close()
    self.file = nil
    self.errorMessage = "기록 저장 실패 · 저장 공간을 확인하세요."
  }
}
#endif
