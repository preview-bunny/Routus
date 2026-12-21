import QuartzCore
import UIKit

/// 검색 중에는 돋보기를 움직이고 결과가 오면 해당 상태의 탐험가만 표시한다.
final class ExplorerStatusImageView: UIImageView {
  /// 검색 화면에서 보여 줄 탐험가의 역할이다.
  enum State {
    /// 응답을 기다리는 중이다.
    case searching
    /// 표시할 장소가 없다.
    case empty
    /// 조회에 실패했다.
    case failure
  }

  /// 원본 72장 중 재생할 프레임의 간격이다.
  ///
  /// 2로 바꾸면 같은 3초 동안 12fps로 재생한다.
  private static let frameStep = 1

  /// 화면에 마지막으로 요청된 상태다.
  private var state: State?
  /// 화면에 표시되는 동안만 유지하는 재생 작업이다.
  private var playback: Task<Void, Never>?

  /// 화면에서 분리되면 재생을 멈추고 다시 표시될 때 접근성 설정을 반영한다.
  override func didMoveToWindow() {
    super.didMoveToWindow()

    /// 화면에 붙어 있는 동안에만 동작 줄이기 설정 변경을 전달받는다.
    let center = NotificationCenter.default
    center.removeObserver(
      self,
      name: UIAccessibility.reduceMotionStatusDidChangeNotification,
      object: nil
    )

    if self.window != nil {
      center.addObserver(
        self,
        selector: #selector(self.updatePlayback),
        name: UIAccessibility.reduceMotionStatusDidChangeNotification,
        object: nil
      )
    }

    self.updatePlayback()
  }

  /// 검색 상태에 맞는 그림을 표시하고 같은 상태에서는 재생 위치를 유지한다.
  ///
  /// - Parameter state: 표시할 검색 상태다. nil이면 이미지를 숨긴다.
  func display(_ state: State?) {
    if self.isHidden != (state == nil) {
      self.isHidden = state == nil
    }

    guard self.state != state else { return }

    self.state = state
    self.updatePlayback()
  }

  /// 현재 프레임만 요청하며 검색 종료 시 남은 재생 시간을 기다리지 않는다.
  @objc private func updatePlayback() {
    self.playback?.cancel()
    self.playback = nil

    switch self.state {
    case .none:
      self.image = nil
    case .empty:
      self.image = UIImage(named: "explorer-no-results")
    case .failure:
      self.image = UIImage(named: "explorer-error")
    case .searching:
      guard
        self.window != nil,
        !UIAccessibility.isReduceMotionEnabled
      else {
        self.image = UIImage(named: "explorer-search-waiting")
        return
      }

      self.image = UIImage(named: "explorer-loading-24fps-01")

      self.playback = Task { [weak self] in
        /// 프레임 처리 시간이 누적되어 재생이 느려지지 않도록 정한 시작 시각이다.
        let start = CACurrentMediaTime()

        while !Task.isCancelled, self?.window != nil {
          /// 원본의 초당 24장 기준으로 경과한 프레임 수다.
          let elapsed = Int((CACurrentMediaTime() - start) * 24)
          /// 선택한 간격에 맞춰 이번에 표시할 프레임을 고른다.
          let frame = elapsed - elapsed % Self.frameStep
          /// 01부터 72까지 순환하는 두 자리 프레임 번호를 포함한 에셋 이름이다.
          let name = String(format: "explorer-loading-24fps-%02d", frame % 72 + 1)

          self?.image = UIImage(named: name)

          /// 다음 프레임을 표시할 시각까지 남은 초 단위 시간이다.
          let delay = start + Double(frame + Self.frameStep) / 24 - CACurrentMediaTime()

          do {
            try await Task.sleep(for: .seconds(max(0.001, delay)))
          } catch {
            // 검색을 마치거나 화면에서 분리하면 대기를 취소한다.
            return
          }
        }
      }
    }
  }
}
