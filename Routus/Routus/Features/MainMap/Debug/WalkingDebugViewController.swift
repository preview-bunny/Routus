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

  /// 지도를 소유한 화면이다.
  private weak var map: MainMapViewController?
  /// 접었을 때 지도 터치 영역을 확보하는 너비 제약이다.
  private var width: NSLayoutConstraint?
  /// 사용자가 상세 정보를 펼쳤는지 나타낸다.
  private var expanded = false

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
    if self.view.isHidden { self.expanded = false }
    self.map?.view.bringSubviewToFront(self.view)
    self.width?.constant = self.expanded ? 248 : 168
    self.actions.isHidden = !self.expanded
    self.summary.isHidden = !self.expanded

    /// 기록 중임을 패널을 접은 상태에서도 표시한다.
    let title = log.isRecording ? "● \(log.count)건 · \(log.brief)" : log.brief
    self.toggle.setTitle(title + (self.expanded ? " ⌃" : " ⌄"), for: .normal)
    self.toggle.titleLabel?.adjustsFontSizeToFitWidth = true
    self.toggle.tintColor = log.isRecording ? .systemYellow : .white
    self.summary.text = log.errorMessage ?? (model.progress == nil ? "마지막 도보 기록" : log.summary)
    /// 기존 파일은 사용자가 삭제를 확인하기 전까지 보존한다.
    let action = log.isRecording ? "기록 종료" : (log.hasLog ? "기록 삭제" : "기록 시작")
    self.record.setTitle(action, for: .normal)
    self.record.isEnabled = log.hasLog || canRecord
    self.export.isEnabled = log.hasLog && !log.isRecording
  }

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
