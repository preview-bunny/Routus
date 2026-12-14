import UIKit

// MARK: - 지도에 그릴 내용

nonisolated struct MapMarker: Equatable, Sendable {
  let id: String
  let coordinate: Coordinate
  let isSelected: Bool
}

nonisolated struct MapRoutePath: Equatable, Sendable {
  let origin: Coordinate
  let destination: Coordinate
  /// 경로를 조회하는 동안에는 `nil`이다.
  let points: [Coordinate]?
}

/// 지도에 그려야 할 전체 상태. 같은 값을 여러 번 적용해도 마커가 중복되지 않는다.
nonisolated struct MapContent: Equatable, Sendable {
  var markers: [MapMarker] = []
  var currentLocation: Coordinate?
  var route: MapRoutePath?
}

// MARK: - 지도 표시 계약

protocol MapDisplayingDelegate: AnyObject {
  /// 지도 엔진이 준비돼 내용을 그릴 수 있게 됐다.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying)
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String)
  /// 마커가 아닌 빈 지도 영역을 탭했다. 드래그와 확대·축소는 전달하지 않는다.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying)
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera)
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String)
}

/// 지도 SDK의 뷰와 제스처를 감싸는 계약. ViewModel은 SDK 객체를 알지 못한다.
protocol MapDisplaying: AnyObject {
  var delegate: MapDisplayingDelegate? { get set }

  /// 스토리보드의 지도 영역 안에 지도를 붙인다.
  func attach(to containerView: UIView)
  /// 화면 표시 상태와 앱 활성 상태에 맞춰 렌더링을 켜거나 끈다.
  func setActive(_ isActive: Bool)
  func apply(_ content: MapContent)
  func moveCamera(to camera: MapCamera, animated: Bool)
  /// 주어진 좌표가 모두 보이도록 확대 수준과 중심을 맞춘다.
  func fit(_ coordinates: [Coordinate])
}

// MARK: - 지도를 쓸 수 없을 때

/// 카카오맵 SDK를 연결하지 못했거나 앱 키가 없을 때 안내를 보여주는 대체 표시.
final class UnavailableMapDisplay: MapDisplaying {
  weak var delegate: MapDisplayingDelegate?
  private let message: String

  init(message: String) {
    self.message = message
  }

  func attach(to containerView: UIView) {
    let label = UILabel()
    label.translatesAutoresizingMaskIntoConstraints = false
    label.text = self.message
    label.numberOfLines = 0
    label.textAlignment = .center
    label.textColor = .secondaryLabel
    label.font = .preferredFont(forTextStyle: .footnote)
    label.adjustsFontForContentSizeCategory = true
    label.isAccessibilityElement = true
    containerView.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
      label.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 32),
      label.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -32)
    ])

    let tap = UITapGestureRecognizer(target: self, action: #selector(self.containerDidTap))
    containerView.addGestureRecognizer(tap)

    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        return
      }
      self.delegate?.mapDisplayDidBecomeReady(self)
    }
  }

  func setActive(_ isActive: Bool) {}

  func apply(_ content: MapContent) {}

  func moveCamera(to camera: MapCamera, animated: Bool) {}

  func fit(_ coordinates: [Coordinate]) {}

  @objc private func containerDidTap() {
    self.delegate?.mapDisplayDidTapBlankArea(self)
  }
}

// MARK: - 마커 이미지

enum MapMarkerImageFactory {
  static func pin(color: UIColor, pointSize: CGFloat) -> UIImage {
    return self.symbol("mappin.circle.fill", color: color, pointSize: pointSize)
  }

  static func routeEnd(symbolName: String, color: UIColor, pointSize: CGFloat) -> UIImage {
    return self.symbol(symbolName, color: color, pointSize: pointSize)
  }

  /// 현재 위치를 나타내는 흰 테두리의 파란 점.
  static func currentLocationDot(diameter: CGFloat) -> UIImage {
    let size = CGSize(width: diameter, height: diameter)
    return UIGraphicsImageRenderer(size: size).image { _ in
      let outer = CGRect(origin: .zero, size: size)
      UIColor.white.setFill()
      UIBezierPath(ovalIn: outer).fill()
      UIColor.systemBlue.setFill()
      UIBezierPath(ovalIn: outer.insetBy(dx: diameter * 0.16, dy: diameter * 0.16)).fill()
    }
  }

  private static func symbol(_ name: String, color: UIColor, pointSize: CGFloat) -> UIImage {
    let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
    let image = UIImage(systemName: name, withConfiguration: configuration) ?? UIImage()
    // 지도 엔진은 다크 모드 색 변환 없이 이미지를 그리므로 색을 고정해 렌더링한다.
    return image.withTintColor(color, renderingMode: .alwaysOriginal)
  }
}
