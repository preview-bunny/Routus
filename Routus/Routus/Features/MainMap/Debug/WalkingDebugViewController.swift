#if DEBUG
import UIKit

/// 도보 안내 중 실시간 값을 표시하고 안내 종료 후에도 기록 공유를 제공한다.
final class WalkingDebugViewController: UIViewController {
  /// 측정 정보를 펼치거나 접는 버튼이다.
  @IBOutlet private weak var toggle: UIButton!
  /// 현재 측정 품질과 안내 판정 요약이다.
  @IBOutlet private weak var summary: UILabel!
  /// 기록 관리 버튼 묶음이다.
  @IBOutlet private weak var actions: UIStackView!
  /// 기록을 시작하거나 종료하고 저장된 파일을 삭제한다.
  @IBOutlet private weak var record: UIButton!
  /// 저장한 CSV 파일을 공유한다.
  @IBOutlet private weak var export: UIButton!

  /// 시뮬레이터에서만 펼치는 제어 버튼 묶음이다.
  @IBOutlet private weak var controls: UIStackView!
  /// 지나온 거리의 비율을 표시하는 막대다.
  @IBOutlet private weak var bar: UIProgressView!
  /// 재생과 일시 정지를 전환한다.
  @IBOutlet private weak var play: UIButton!
  /// 이탈과 복귀를 전환한다.
  @IBOutlet private weak var deviation: UIButton!
  /// 목적지에서 도착 판정을 시험한다.
  @IBOutlet private weak var arrival: UIButton!
  /// 재생을 끝내고 GPS 입력으로 돌아간다.
  @IBOutlet private weak var reset: UIButton!

  /// 지도를 소유한 화면이다.
  private weak var map: MainMapViewController?
  /// 접었을 때 지도 터치 영역을 확보하는 너비 제약이다.
  private var width: NSLayoutConstraint?
  /// 사용자가 상세 정보를 펼쳤는지 나타낸다.
  private var expanded = false

  #if targetEnvironment(simulator)
  /// 새 위치가 없어도 마지막 수신 이후 경과 시간을 갱신하는 작업이다.
  private var refresh: Task<Void, Never>?
  #endif

  // MARK: - 패널 구성과 표시

  /// 지도 위에 자식 화면을 연결한다.
  ///
  /// - Parameters:
  ///   - map: 현재 메인 지도 화면이다.
  ///   - card: 버튼을 배치할 기준이 되는 안내 카드다.
  func attach(to map: MainMapViewController, below card: UIView) {
    self.map = map
    map.addChild(self)
    map.view.addSubview(self.view)
    self.view.translatesAutoresizingMaskIntoConstraints = false
    self.view.layer.cornerRadius = 12
    self.view.tintColor = .white
    self.configureLegibility()
    self.width = self.view.widthAnchor.constraint(equalToConstant: 100)
    self.width?.isActive = true
    NSLayoutConstraint.activate([
      self.view.leadingAnchor.constraint(
        equalTo: map.view.safeAreaLayoutGuide.leadingAnchor,
        constant: 12
      ),
      self.view.topAnchor.constraint(equalTo: card.bottomAnchor, constant: 8)
    ])
    self.didMove(toParent: map)
    self.render()
  }

  /// 지도 글자가 비치거나 값이 바뀔 때 숫자 폭이 흔들려 읽기 어려운 문제를 막는다.
  private func configureLegibility() {
    /// 지도 위에서도 글자가 비치지 않도록 투명도 없는 배경색이다.
    let background = UIColor(red: 0.04, green: 0.12, blue: 0.10, alpha: 1)
    self.view.backgroundColor = background
    self.view.clipsToBounds = true
    self.summary.backgroundColor = background
    self.summary.textColor = .white
    self.summary.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    self.summary.lineBreakMode = .byWordWrapping
    self.summary.setContentCompressionResistancePriority(.required, for: .vertical)
  }

  /// 저장 상태와 안내 상태에 맞춰 버튼과 측정값을 갱신한다.
  func render() {
    guard let model = self.map?.viewModel else { return }

    /// 안내 화면을 떠나도 마지막 파일을 공유할 수 있는 기록기다.
    let log = model.walkingDebug
    /// 진행 중인 안내에서만 새 측정을 기록할 수 있다.
    let canRecord = model.progress?.hasArrived == false
    self.view.isHidden = model.progress == nil && !log.hasLog
    if self.view.isHidden {
      self.expanded = false
    }
    self.map?.view.bringSubviewToFront(self.view)
    self.width?.constant = self.expanded ? 280 : 188
    self.summary.textColor = .white
    self.actions.isHidden = !self.expanded
    self.summary.isHidden = !self.expanded

    /// 기록 중임을 패널을 접은 상태에서도 표시한다.
    let title = log.isRecording ? "● \(log.count)건 · \(log.brief)" : log.brief
    self.toggle.setTitle(title + (self.expanded ? " ⌃" : " ⌄"), for: .normal)
    self.toggle.titleLabel?.adjustsFontSizeToFitWidth = true
    self.toggle.tintColor = log.isRecording ? .systemYellow : .white
    self.summary.text = log.errorMessage ?? (model.progress == nil ? "마지막 도보 기록" : log.summary)
    #if targetEnvironment(simulator)
    self.renderSimulation(model)
    #endif
    /// 기존 파일은 사용자가 삭제를 확인하기 전까지 보존한다.
    let action = log.isRecording ? "기록 종료" : (log.hasLog ? "기록 삭제" : "기록 시작")
    self.record.setTitle(action, for: .normal)
    self.record.isEnabled = log.hasLog || canRecord
    self.export.isEnabled = log.hasLog && !log.isRecording
  }

  // MARK: - 시뮬레이터 제어와 현황 표시

  /// 시뮬레이터에서 선택한 동작을 지도에 전달한다.
  ///
  /// - Parameter sender: 사용자가 누른 제어 버튼이다.
  @IBAction private func simulate(_ sender: UIButton) {
    #if targetEnvironment(simulator)
    guard let model = self.map?.viewModel else { return }

    switch sender {
    case self.play: model.controlSimulation(.play)
    case self.deviation: model.controlSimulation(.deviation)
    case self.arrival: model.controlSimulation(.arrival)
    case self.reset: model.controlSimulation(.reset)
    default: break
    }
    #endif
  }

  #if targetEnvironment(simulator)
  /// 진행률과 제어 상태를 안내 중에만 표시한다.
  ///
  /// - Parameter model: 지도에서 사용 중인 안내 및 모의 보행 상태다.
  private func renderSimulation(_ model: MainMapViewModel) {
    /// 접거나 안내가 끝나면 위치 제어 영역을 감춘다.
    let hidden = !self.expanded || model.progress == nil
    self.controls.isHidden = hidden
    self.bar.isHidden = hidden
    if hidden {
      self.refresh?.cancel()
      self.refresh = nil
    }
    guard let progress = model.progress else { return }

    /// 실시간 안내와 구분할 재생 상태다.
    let simulation = model.simulation
    /// 파일 기록 여부와 별개로 현재 위치 입력의 출처를 표시한다.
    let source = simulation == nil ? "GPS" : (simulation?.isPlaying == true ? "모의 이동" : "모의 정지")
    /// 파일 기록 중에는 저장한 측정 건수를 유지한다.
    let log = model.walkingDebug

    /// 도착과 이탈을 정상 진행과 구별하는 색상이다.
    let color: UIColor = progress.hasArrived ? .systemTeal
      : (progress.isOffRoute ? .systemOrange : .systemGreen)

    /// 첫 위치를 받기 전에도 잔여 거리를 표시한다.
    let status = log.brief == "GPS" ? "대기 · \(progress.remainingMeters)m" : log.brief
    /// 접혀 있을 때에도 현재 입력과 기록 여부가 보이는 제목이다.
    let prefix = log.isRecording ? "● \(log.count)건 " : ""
    self.toggle.setTitle(
      prefix + source + " · " + status + (self.expanded ? " ⌃" : " ⌄"),
      for: .normal
    )
    guard !hidden else { return }

    self.bar.progress = Float(progress.completedPercent) / 100
    self.bar.progressTintColor = log.lastReceived == nil ? .systemYellow : color
    self.summary.textColor = log.lastReceived == nil || progress.isOffRoute
      ? .systemYellow : .white
    self.play.setTitle(simulation?.isPlaying == true ? "일시 정지" : "이동 시작", for: .normal)
    self.deviation.setTitle(simulation?.deviation == nil ? "이탈" : "복귀", for: .normal)
    self.play.isEnabled = !progress.hasArrived && simulation?.deviation == nil
    self.deviation.isEnabled = !progress.hasArrived
    self.arrival.isEnabled = !progress.hasArrived
    self.updateSummary(model)
    if self.refresh == nil {
      self.refresh = Task { [weak self, weak model] in
        while !Task.isCancelled {
          do {
            try await Task.sleep(for: .seconds(1))
          } catch {
            return
          }

          guard let self, let model, !Task.isCancelled else { return }

          self.updateSummary(model)
        }
      }
    }
  }

  /// 위치 대기와 수신 중단을 구분하고 마지막 값의 시점을 표시한다.
  ///
  /// - Parameter model: 현재 경로와 측정값이 있는 지도 상태다.
  private func updateSummary(_ model: MainMapViewModel) {
    guard let progress = model.progress else { return }

    /// 파일 기록과 독립적으로 갱신되는 측정 요약이다.
    let log = model.walkingDebug
    /// 대기 상태에서는 가상 이동을 시작하는 방법을 안내한다.
    var text = log.summary
    if model.simulation != nil {
      text = text.replacingOccurrences(of: "GPS 수신", with: "모의 위치")
    }
    if log.brief == "GPS" {
      text = "진행 0% · 잔여 \(progress.remainingMeters)m\n위치 수신 대기 · 이동 시작을 눌러 보세요"
    } else if let last = log.lastReceived {
      text += "\n마지막 수신 \(max(0, Int(-last.timeIntervalSinceNow)))초 전"
    }
    self.summary.text = [log.errorMessage, text].compactMap { $0 }.joined(separator: "\n")
  }
  #endif

  // MARK: - 패널 전환과 기록 관리

  /// 기록을 중단하지 않고 패널의 표시 범위만 바꾼다.
  @IBAction private func togglePanel() {
    self.expanded.toggle()
    self.render()
  }

  /// 새 기록을 시작하거나 현재 기록을 닫고 삭제할 때는 확인을 요청한다.
  @IBAction private func toggleRecording() {
    guard let map = self.map else { return }

    /// 지도 상태와 공유하는 기록기다.
    let log = map.viewModel.walkingDebug
    if log.isRecording {
      log.stop()
    } else if log.hasLog {
      map.coordinator?.confirmDebugLogDeletion { [weak self] in
        log.deleteLog()
        self?.render()
      }
    } else if map.viewModel.progress?.hasArrived == false {
      log.start()
    }
    self.render()
  }

  /// 닫힌 파일만 시스템 공유 화면에 전달한다.
  @IBAction private func share() {
    guard let log = self.map?.viewModel.walkingDebug, log.hasLog, !log.isRecording else { return }

    self.map?.coordinator?.shareDebugLog(log.url, from: self.export)
  }
}
#endif
