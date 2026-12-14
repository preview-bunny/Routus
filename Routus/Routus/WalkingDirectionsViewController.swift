import UIKit

/// 실제 길찾기 연결 전 예시 경로와 선택한 장소의 주소를 표시합니다.
final class WalkingDirectionsViewController: UIViewController {
  /// 출발지와 도착지 주소를 담는 카드입니다.
  @IBOutlet private weak var addressCard: UIView!
  /// 상세 화면에서 전달한 도착 주소를 표시합니다.
  @IBOutlet private weak var destinationAddressLabel: UILabel!

  /// 예시 도로와 경로를 그리는 지도입니다.
  @IBOutlet private weak var mapView: WalkingDirectionsPreviewMapView!
  /// 미리보기와 안내 시작 버튼을 담는 하단 영역입니다.
  @IBOutlet private weak var routePanel: UIView!

  /// 내비게이션 바가 없을 때 표시하는 닫기 영역입니다.
  @IBOutlet private weak var standaloneBackControl: UIView!
  /// 닫기 영역을 숨길 때 여백도 제거하는 높이 제약입니다.
  @IBOutlet private weak var standaloneBackHeight: NSLayoutConstraint!

  /// 예시 지도를 한 단계 확대하는 버튼입니다.
  @IBOutlet private weak var zoomInButton: UIButton!
  /// 예시 지도를 한 단계 축소하는 버튼입니다.
  @IBOutlet private weak var zoomOutButton: UIButton!

  /// 경로 미리보기를 요청하는 버튼입니다.
  @IBOutlet private weak var previewButton: UIButton!
  /// 도보 안내 시작을 요청하는 버튼입니다.
  @IBOutlet private weak var startButton: UIButton!

  /// 상세 화면에서 전달받은 예시 경로의 도착 주소입니다.
  var destinationAddress: String?

  /// 하단 탭을 숨긴 채 예시 경로를 엽니다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.hidesBottomBarWhenPushed = true
  }

  /// 예시 경로를 표시하고 현재 확대 단계에 맞게 버튼을 설정합니다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.styleScreen()
    self.mapView.showsRoute = true
    self.renderZoomButtons()
  }

  /// 화면이 나타날 때 도착 주소와 뒤로 가기 버튼을 갱신합니다.
  ///
  /// - Parameter animated: 전환 애니메이션 적용 여부입니다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    /// 내비게이션 바 대신 별도 닫기 버튼이 필요한지 나타냅니다.
    let isStandalone = self.navigationController == nil
    self.standaloneBackControl.isHidden = !isStandalone
    self.standaloneBackHeight.constant = isStandalone ? 44 : 0
    self.navigationController?.setNavigationBarHidden(false, animated: animated)

    /// 공백을 제외한 도착 주소입니다.
    let address = self.destinationAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.destinationAddressLabel.text = address.flatMap { $0.isEmpty ? nil : $0 } ?? "주소 정보 없음"
  }

  /// 주소 카드와 경로 패널, 지도 조작 버튼의 모양을 설정합니다.
  private func styleScreen() {
    self.view.backgroundColor = DirectionsPalette.paper
    self.addressCard.backgroundColor = DirectionsPalette.surface
    self.addressCard.layer.cornerRadius = 18
    self.routePanel.backgroundColor = DirectionsPalette.paper
    self.routePanel.layer.cornerRadius = 24
    self.routePanel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    self.setIcon("plus", title: "예시 지도 확대", on: self.zoomInButton)
    self.setIcon("minus", title: "예시 지도 축소", on: self.zoomOutButton)

    /// 안내 시작 버튼의 제목과 채우기 색상 설정입니다.
    var start = UIButton.Configuration.filled()
    start.title = "안내 시작"
    start.baseBackgroundColor = DirectionsPalette.buttonGreen
    start.baseForegroundColor = .white
    start.cornerStyle = .large
    self.startButton.configuration = start

    /// 미리보기 버튼의 제목과 테두리 설정입니다.
    var preview = UIButton.Configuration.bordered()
    preview.title = "미리보기"
    preview.cornerStyle = .large
    preview.baseForegroundColor = DirectionsPalette.textGreen
    preview.background.strokeColor = DirectionsPalette.textGreen
    preview.background.strokeWidth = 1
    self.previewButton.configuration = preview
  }

  /// 지도 조작 버튼에 아이콘과 접근성 이름을 적용합니다.
  ///
  /// - Parameters:
  ///   - symbol: 아이콘으로 사용할 시스템 이미지 이름입니다.
  ///   - title: 화면 읽기 기능으로 안내할 버튼 이름입니다.
  ///   - button: 아이콘과 이름을 적용할 버튼입니다.
  private func setIcon(_ symbol: String, title: String, on button: UIButton) {
    /// 아이콘의 크기와 배경색을 지정할 버튼 설정입니다.
    var configuration = UIButton.Configuration.filled()
    configuration.image = UIImage(systemName: symbol)
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: 17,
      weight: .semibold
    )
    configuration.baseBackgroundColor = DirectionsPalette.surface
    configuration.baseForegroundColor = .label
    configuration.cornerStyle = .medium
    button.configuration = configuration
    button.accessibilityLabel = title
  }

  /// 최소 및 최대 확대 단계에서 해당 방향의 버튼을 비활성화합니다.
  private func renderZoomButtons() {
    self.zoomOutButton.isEnabled = self.mapView.zoomLevel > 0
    self.zoomInButton.isEnabled = self.mapView.zoomLevel < WalkingDirectionsPreviewMapView.maxZoom
  }

  /// 별도로 열린 예시 경로 화면을 닫습니다.
  @IBAction private func goBack() {
    self.dismiss(animated: true)
  }

  /// 미리보기 기능이 준비 중임을 알립니다.
  @IBAction private func showPreviewUnavailable() {
    /// 미리보기 준비 상태를 표시할 안내 창입니다.
    let alert = UIAlertController(
      title: "아직은 준비중입니다.",
      message: nil,
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }

  /// 지도를 한 단계 확대하고 버튼 상태를 갱신합니다.
  @IBAction private func zoomIn() {
    self.mapView.zoomLevel += 1
    self.renderZoomButtons()
  }

  /// 지도를 한 단계 축소하고 버튼 상태를 갱신합니다.
  @IBAction private func zoomOut() {
    self.mapView.zoomLevel -= 1
    self.renderZoomButtons()
  }

  /// 현재 위치 버튼을 누르면 위치를 확인할 수 없다고 안내합니다.
  @IBAction private func locate() {
    self.showLocationUnavailable()
  }

  /// 안내 시작을 누르면 출발 위치가 필요하다고 알립니다.
  @IBAction private func startDirections() {
    self.showLocationUnavailable()
  }

  /// 현재 위치를 확인할 수 없어 안내를 시작할 수 없음을 알립니다.
  private func showLocationUnavailable() {
    /// 출발 위치가 필요하다는 설명을 담은 안내 창입니다.
    let alert = UIAlertController(
      title: "현재 위치를 확인할 수 없어요.",
      message: "도보 안내를 시작하려면 출발 위치가 필요해요.",
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}

/// 고정된 도로와 도보 경로를 예시로 그리는 지도 뷰입니다.
final class WalkingDirectionsPreviewMapView: UIView {
  /// 지도에서 허용하는 최대 확대 단계입니다.
  static let maxZoom = 2

  /// 기본 크기를 0으로 하는 확대 단계입니다.
  ///
  /// 값이 바뀌면 지도를 다시 그립니다.
  var zoomLevel = 0 { didSet { self.setNeedsDisplay() } }
  /// 예시 경로와 양 끝의 위치 표시를 그릴지 결정합니다.
  ///
  /// 값이 바뀌면 지도를 다시 그립니다.
  var showsRoute = false { didSet { self.setNeedsDisplay() } }

  /// 뷰 크기나 화면 모드가 바뀌면 지도를 다시 그리도록 설정합니다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.contentMode = .redraw
    self.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
      (view: WalkingDirectionsPreviewMapView, _) in
      view.setNeedsDisplay()
    }
  }

  /// 현재 확대 단계와 화면 모드에 맞춰 예시 지도를 그립니다.
  ///
  /// - Parameter rect: 다시 그려야 하는 뷰의 영역이며 단위는 포인트입니다.
  override func draw(_ rect: CGRect) {
    /// 지도 좌표 변환과 도형 그리기에 사용할 그래픽 환경입니다.
    guard let context = UIGraphicsGetCurrentContext() else { return }

    /// 어두운 모드의 지도 색상을 사용할지 나타냅니다.
    let dark = self.traitCollection.userInterfaceStyle == .dark
    (dark
      ? UIColor(white: 0.22, alpha: 1)
      : UIColor(red: 0.92, green: 0.90, blue: 0.83, alpha: 1)
    ).setFill()
    context.fill(self.bounds)

    /// 기준 지도가 뷰를 채우도록 계산한 배율에 확대 단계를 반영한 값입니다.
    let scale = max(self.bounds.width / 400, self.bounds.height / 780)
      * (1 + CGFloat(self.zoomLevel) * 0.18)
    context.translateBy(x: self.bounds.midX, y: self.bounds.midY)
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -200, y: -390)
    context.setLineJoin(.round)
    context.setLineCap(.round)

    /// 강을 채우는 색상입니다.
    let water = dark
      ? UIColor(red: 0.16, green: 0.29, blue: 0.33, alpha: 1)
      : UIColor(red: 0.78, green: 0.87, blue: 0.90, alpha: 1)
    /// 공원을 채우는 색상입니다.
    let park = dark
      ? UIColor(red: 0.19, green: 0.28, blue: 0.18, alpha: 1)
      : UIColor(red: 0.82, green: 0.89, blue: 0.74, alpha: 1)
    water.setFill()
    self.path(
      [(333, -500), (308, 174), (352, 403), (329, 594), (408, 791), (760, 1300), (760, -500)],
      closed: true
    ).fill()
    park.setFill()
    self.path([(-60, 389), (61, 345), (98, 439), (40, 505), (-70, 517)], closed: true).fill()
    self.path([(219, 535), (263, 515), (304, 567), (273, 623), (215, 600)], closed: true).fill()

    /// 골목과 큰길 내부를 그리는 색상입니다.
    let street = dark ? UIColor(white: 0.36, alpha: 1) : UIColor(white: 0.99, alpha: 1)
    street.setStroke()
    /// 가로 도로를 배치할 세로 위치입니다.
    for offset in stride(from: -304, through: 960, by: 58) {
      /// 가로 도로의 기준 세로 좌표입니다.
      let y = CGFloat(offset)
      /// 각 가로 도로의 중심선입니다.
      let road = self.path([(-270, y + 145), (119, y + 15), (210, y), (320, y - 18)])
      road.lineWidth = 7
      road.stroke()
    }

    /// 세로 도로를 배치할 가로 위치입니다.
    for offset in stride(from: -205, through: 224, by: 52) {
      /// 세로 도로의 기준 가로 좌표입니다.
      let x = CGFloat(offset)
      /// 각 세로 도로의 중심선입니다.
      let road = self.path(
        [(x - 48, -420), (x + 42, 208), (x + 101, 402), (x + 60, 607), (x + 25, 1280)]
      )
      road.lineWidth = 7
      road.stroke()
    }

    /// 외곽선과 내부를 겹쳐 그리는 큰길의 중심선입니다.
    let avenue = self.path(
      [
        (-240, 650), (132, 509), (220, 468), (251, 389),
        (211, 325), (257, 277), (243, 203), (180, -200)
      ]
    )
    (dark
      ? UIColor(white: 0.45, alpha: 1)
      : UIColor(red: 0.98, green: 0.92, blue: 0.71, alpha: 1)
    ).setStroke()
    avenue.lineWidth = 17
    avenue.stroke()
    street.setStroke()
    avenue.lineWidth = 10
    avenue.stroke()

    guard self.showsRoute else { return }
    /// 출발점에서 도착점까지 이어지는 예시 도보 경로입니다.
    let route = self.path([(132, 509), (220, 468), (251, 389), (211, 325), (257, 277), (243, 203)])
    DirectionsPalette.buttonGreen.setStroke()
    route.lineWidth = 7
    route.stroke()
    self.drawMarker(x: 132, y: 509, color: .systemBlue)
    self.drawMarker(x: 243, y: 203, color: .systemRed)
  }

  /// 주어진 점을 순서대로 연결해 선이나 도형을 만듭니다.
  ///
  /// - Parameters:
  ///   - points: 기준 지도에서 연결할 가로와 세로 좌표 쌍입니다.
  ///   - closed: 마지막 점과 첫 점을 연결할지 나타냅니다.
  /// - Returns: 점을 순서대로 연결한 경로이며 입력이 비어 있으면 빈 경로입니다.
  private func path(_ points: [(CGFloat, CGFloat)], closed: Bool = false) -> UIBezierPath {
    /// 입력 순서대로 선분을 추가할 경로입니다.
    let path = UIBezierPath()
    /// 경로를 시작할 첫 번째 좌표입니다.
    guard let first = points.first else { return path }
    path.move(to: CGPoint(x: first.0, y: first.1))
    /// 현재 선분의 끝점으로 사용할 가로와 세로 좌표입니다.
    for (x, y) in points.dropFirst() {
      path.addLine(to: CGPoint(x: x, y: y))
    }
    if closed { path.close() }
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    return path
  }

  /// 경로의 출발점이나 도착점에 흰색 테두리의 원을 그립니다.
  ///
  /// - Parameters:
  ///   - x: 기준 지도에서 원 중심의 가로 좌표입니다.
  ///   - y: 기준 지도에서 원 중심의 세로 좌표입니다.
  ///   - color: 원 내부를 채울 색상입니다.
  private func drawMarker(x: CGFloat, y: CGFloat, color: UIColor) {
    /// 지정한 위치를 중심으로 그리는 원형 표시입니다.
    let marker = UIBezierPath(ovalIn: CGRect(x: x - 8, y: y - 8, width: 16, height: 16))
    color.setFill()
    marker.fill()
    UIColor.white.setStroke()
    marker.lineWidth = 3
    marker.stroke()
  }
}

/// 예시 길찾기 화면에서 사용하는 색상 모음입니다.
private enum DirectionsPalette {
  /// 안내 시작 버튼과 예시 경로에 사용하는 녹색입니다.
  static let buttonGreen = UIColor(red: 0.29, green: 0.45, blue: 0.14, alpha: 1)
  /// 화면 모드에 맞춰 조정하는 미리보기 글자와 테두리 색상입니다.
  static let textGreen = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.73, green: 0.84, blue: 0.59, alpha: 1)
      : DirectionsPalette.buttonGreen
  }

  /// 주소 카드와 지도 조작 버튼의 배경색입니다.
  static let surface = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.19, green: 0.21, blue: 0.17, alpha: 1)
      : UIColor(red: 1, green: 0.99, blue: 0.96, alpha: 1)
  }
  /// 화면과 하단 경로 패널의 배경색입니다.
  static let paper = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.13, green: 0.15, blue: 0.12, alpha: 1)
      : UIColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 1)
  }
}
