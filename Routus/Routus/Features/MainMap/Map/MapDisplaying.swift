import UIKit

// MARK: - 지도에 그릴 내용

/// 지도에 표시할 장소 마커 한 개를 나타낸다.
nonisolated struct MapMarker: Equatable, Sendable {
  /// 마커에 연결된 장소 ID.
  let id: String
  /// 마커를 표시할 좌표.
  let coordinate: Coordinate
  /// 선택된 마커인지 여부.
  let isSelected: Bool
}

/// 지도에 표시할 도보 경로의 출발지, 도착지, 경로선을 나타낸다.
nonisolated struct MapRoutePath: Equatable, Sendable {
  /// 경로의 출발지 좌표.
  let origin: Coordinate
  /// 경로의 도착지 좌표.
  let destination: Coordinate
  /// 경로를 조회하는 동안에는 `nil`이다.
  var points: [Coordinate]?
}

/// 지도에 그려야 할 전체 상태. 같은 값을 여러 번 적용해도 마커가 중복되지 않는다.
nonisolated struct MapContent: Equatable, Sendable {
  /// 표시할 장소 마커 목록.
  var markers: [MapMarker] = []
  /// 표시할 현재 위치. 없으면 nil이다.
  var currentLocation: Coordinate?
  /// 표시할 도보 경로. 없으면 nil이다.
  var route: MapRoutePath?
  /// 내 위치만 보는 동안 경로 데이터는 보관하고 선과 양쪽 핀만 숨긴다.
  var hidesRoute = false
}

// MARK: - 지도 표시 계약

/// 지도 표시 객체가 화면에 알리는 이벤트를 정의한다.
protocol MapDisplayingDelegate: AnyObject {
  /// 지도 엔진이 준비돼 내용을 그릴 수 있게 됐다.
  ///
  /// - Parameter map: 준비를 마친 지도 표시 객체.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying)

  /// 장소 마커를 탭했음을 알린다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - id: 마커에 연결된 장소 ID.
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String)

  /// 마커가 아닌 빈 지도 영역을 탭했다. 드래그와 확대·축소는 전달하지 않는다.
  ///
  /// - Parameter map: 탭 이벤트를 보낸 지도 표시 객체.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying)

  /// 사용자가 지도를 직접 이동하거나 확대하기 시작했음을 알린다.
  ///
  /// - Parameter map: 사용자가 조작한 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying)

  /// 지도 이동이 멈췄음을 알린다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - camera: 지도 카메라.
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera)

  /// 지도를 쓸 수 없는 오류가 났음을 알린다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - message: 사용자에게 보여줄 메시지.
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String)
}

/// 지도 SDK의 뷰와 제스처를 감싸는 계약. ViewModel은 SDK 객체를 알지 못한다.
protocol MapDisplaying: AnyObject {
  /// 지도 이벤트를 전달받는 대상.
  var delegate: MapDisplayingDelegate? { get set }

  /// 현재 지도에서 허용하는 확대 단계 범위다.
  var zoomRange: ClosedRange<Int> { get }

  /// 스토리보드의 지도 영역 안에 지도를 붙인다.
  ///
  /// - Parameter containerView: 지도를 담을 뷰.
  func attach(to containerView: UIView)

  /// 화면 표시 상태와 앱 활성 상태에 맞춰 렌더링을 켜거나 끈다.
  ///
  /// - Parameter isActive: 지도 렌더링을 활성화할지 여부.
  func setActive(_ isActive: Bool)

  /// 지도에 그릴 내용을 반영한다.
  ///
  /// - Parameter content: 지도에 그릴 내용.
  func apply(_ content: MapContent)

  /// 카메라를 지정한 위치와 확대 수준으로 옮긴다.
  ///
  /// - Parameters:
  ///   - camera: 지도 카메라.
  ///   - animated: 애니메이션을 적용할지 여부.
  func moveCamera(to camera: MapCamera, animated: Bool)

  /// 진행 방향을 위로 놓고 전체 도보 경로를 보여준다.
  ///
  /// - Parameter viewport: 안내창을 제외한 공간에 맞춘 경로 표시 범위다.
  func fit(_ viewport: WalkingViewport)
}

// MARK: - 지도를 쓸 수 없을 때

/// 카카오맵 SDK를 연결하지 못했거나 앱 키가 없을 때 안내를 보여주는 대체 표시.
final class UnavailableMapDisplay: MapDisplaying {
  /// 지도 이벤트를 전달받는 대상.
  weak var delegate: MapDisplayingDelegate?
  /// 지도를 사용할 수 없을 때는 확대와 축소를 모두 제한한다.
  let zoomRange = 0...0
  /// 지도를 쓸 수 없는 이유를 설명하는 문구.
  private let message: String

  /// 지도를 쓸 수 없는 이유를 담아 만든다.
  ///
  /// - Parameter message: 지도를 쓸 수 없는 이유를 설명하는 문구.
  init(message: String) {
    self.message = message
  }

  /// 컨테이너에 안내 문구를 보여주고 탭 이벤트를 연결한다.
  ///
  /// - Parameter containerView: 지도를 붙일 컨테이너 뷰.
  func attach(to containerView: UIView) {
    /// 안내 문구를 보여줄 레이블.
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
    NSLayoutConstraint.activate(
      [
        label.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
        label.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 32),
        label.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -32)
      ]
    )

    /// 빈 곳 탭을 감지하는 제스처.
    let tap = UITapGestureRecognizer(target: self, action: #selector(self.containerDidTap))
    containerView.addGestureRecognizer(tap)

    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        return
      }
      self.delegate?.mapDisplayDidBecomeReady(self)
    }
  }

  /// 렌더링할 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameter isActive: 렌더링을 켤지 여부.
  func setActive(_ isActive: Bool) {}

  /// 그릴 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameter content: 지도에 그릴 내용.
  func apply(_ content: MapContent) {}

  /// 움직일 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameters:
  ///   - camera: 지도 카메라.
  ///   - animated: 애니메이션을 적용할지 여부.
  func moveCamera(to camera: MapCamera, animated: Bool) {}

  /// 맞출 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameter viewport: 도보 경로의 표시 범위다.
  func fit(_ viewport: WalkingViewport) {}

  /// 안내 영역을 누르면 빈 지도 탭으로 전달한다.
  @objc private func containerDidTap() {
    self.delegate?.mapDisplayDidTapBlankArea(self)
  }
}

// MARK: - 마커 이미지

/// 지도 마커와 현재 위치 점에 쓰는 이미지를 만든다.
enum MapMarkerImageFactory {
  /// 장소 마커로 쓰는 핀 이미지를 만든다.
  ///
  /// - Parameters:
  ///   - color: 입힐 색.
  ///   - pointSize: 심볼의 크기(포인트).
  /// - Returns: 지정한 색의 핀 이미지.
  static func pin(color: UIColor, pointSize: CGFloat) -> UIImage {
    return self.symbol("mappin.circle.fill", color: color, pointSize: pointSize)
  }

  /// 현재 위치를 나타내는 흰 테두리의 파란 점.
  static func currentLocationDot(diameter: CGFloat) -> UIImage {
    /// 점 이미지의 크기.
    let size = CGSize(width: diameter, height: diameter)
    return UIGraphicsImageRenderer(size: size).image { _ in
      /// 흰 테두리를 그릴 바깥 원의 영역.
      let outer = CGRect(origin: .zero, size: size)
      UIColor.white.setFill()
      UIBezierPath(ovalIn: outer).fill()
      UIColor.systemBlue.setFill()
      UIBezierPath(ovalIn: outer.insetBy(dx: diameter * 0.16, dy: diameter * 0.16)).fill()
    }
  }

  /// SF Symbol에 색을 고정해 입힌 이미지를 만든다.
  ///
  /// - Parameters:
  ///   - name: SF Symbol 이름.
  ///   - color: 입힐 색.
  ///   - pointSize: 심볼의 크기(포인트).
  /// - Returns: 색이 고정된 심볼 이미지.
  private static func symbol(_ name: String, color: UIColor, pointSize: CGFloat) -> UIImage {
    /// 심볼의 크기와 굵기 설정.
    let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
    /// 색을 입히기 전의 심볼 이미지.
    let image = UIImage(systemName: name, withConfiguration: configuration) ?? UIImage()
    // 지도 엔진은 다크 모드 색 변환 없이 이미지를 그리므로 색을 고정해 렌더링한다.
    return image.withTintColor(color, renderingMode: .alwaysOriginal)
  }
}
