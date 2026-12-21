import AVFoundation
import UIKit

/// 시뮬레이터에서 다크 모드 리소스와 화면 전환을 확인한다.
extension IntegrationChecks {
  /// 라이트와 다크 모드를 오가며 외곽선과 이미지가 함께 갱신되는지 확인한다.
  ///
  /// - Throws: 캡처 저장이나 애니메이션 대기 중 발생한 오류를 전달한다.
  func checkAppearance() async throws {
    /// 테마 변경을 실제 창에서 받는 테스트 카드다.
    let card = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 160))
    card.backgroundColor = .routusCard
    card.applyRoutusBorder()
    self.navigation.view.addSubview(card)
    defer { card.removeFromSuperview() }

    /// 실제 검색 화면에서 사용하는 로딩 이미지다.
    let explorer = ExplorerStatusImageView(frame: card.bounds)
    card.addSubview(explorer)

    for style in [UIUserInterfaceStyle.light, .dark, .light] {
      card.overrideUserInterfaceStyle = style
      card.layoutIfNeeded()

      /// 다크 모드에만 적용되는 카드 테두리의 기대 두께다.
      let width: CGFloat = style == .dark ? 1 : 0
      self.record(card.layer.borderWidth == width, "테마 전환 시 카드 경계 갱신 \(style.rawValue)")
      guard style == .dark else { continue }

      try self.captureAssets(traits: card.traitCollection)

      /// 로딩 한 주기에 필요한 원본 이미지가 빠짐없이 들어 있는지 나타낸다.
      let complete = (1...72).allSatisfy { frame in
        UIImage(named: String(format: "explorer-loading-24fps-%02d", frame)) != nil
      }
      self.record(complete, "탐험가 로딩 72프레임")

      explorer.display(.searching)
      defer { explorer.display(nil) }

      /// 동작 줄이기가 켜져 있을 때는 첫 이미지를 계속 표시한다.
      let first = explorer.image

      try await Task.sleep(for: .milliseconds(750))

      self.record(
        UIAccessibility.isReduceMotionEnabled || first !== explorer.image,
        "동작 설정에 맞춰 탐험가 프레임 교체"
      )

      try await Task.sleep(for: .milliseconds(2450))

      self.record(explorer.image != nil, "검색 대기 한 주기 후 이미지 유지")
    }
  }

  /// 배경과 탐험가 이미지를 실제 다크 배경에 나란히 렌더링한다.
  ///
  /// - Parameter traits: 다크 모드가 적용된 카드의 화면 환경이다.
  /// - Throws: 다크 이미지 미리보기를 저장할 수 없으면 오류를 전달한다.
  private func captureAssets(traits: UITraitCollection) throws {
    /// 한 줄에 세 장씩 비교할 원본 에셋 이름이다.
    let names = [
      "profile-paper", "place-information", "location-permission",
      "recommendation-memo", "login-note", "location-permission-pin",
      "explorer-profile", "explorer-location-permission", "explorer-activity-complete",
      "explorer-search-waiting", "explorer-no-results", "explorer-error",
      "explorer-loading-24fps-01", "explorer-loading-24fps-36", "explorer-loading-24fps-72"
    ]

    /// 실기기 배율과 관계없이 같은 크기로 비교할 미리보기다.
    let size = CGSize(width: 480, height: 800)
    /// 캡처 파일의 화면 배율 설정이다.
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1

    /// 원본 종횡비를 유지한 다크 모드 비교 이미지다.
    let preview = UIGraphicsImageRenderer(size: size, format: format).image { context in
      UIColor.routusCanvas.resolvedColor(with: traits).setFill()
      context.fill(CGRect(origin: .zero, size: size))
      for (index, name) in names.enumerated() {
        guard let image = UIImage(named: name, in: nil, compatibleWith: traits) else {
          self.record(false, "이미지 누락 \(name)")
          continue
        }

        /// 각 이미지가 들어갈 정사각형의 범위다.
        let tile = CGRect(x: index % 3 * 160, y: index / 3 * 160, width: 160, height: 160)

        image.draw(in: AVMakeRect(aspectRatio: image.size, insideRect: tile.insetBy(dx: 6, dy: 6)))
      }
    }

    try preview.pngData()?.write(to: URL.documentsDirectory.appending(path: "dark-assets.png"))
  }
}
