import UIKit

final class WalkingDirectionsViewController: UIViewController {
  @IBOutlet private weak var addressCard: UIView!
  @IBOutlet private weak var destinationNameLabel: UILabel!
  @IBOutlet private weak var destinationAddressLabel: UILabel!
  @IBOutlet private weak var mapView: WalkingDirectionsPreviewMapView!
  @IBOutlet private weak var mapNoteLabel: UILabel!
  @IBOutlet private weak var routePanel: UIView!
  @IBOutlet private weak var routeContent: UIStackView!
  @IBOutlet private weak var routeSummaryLabel: UILabel!
  @IBOutlet private weak var stepsLabel: UILabel!
  @IBOutlet private weak var standaloneBackControl: UIView!
  @IBOutlet private weak var standaloneBackHeight: NSLayoutConstraint!
  @IBOutlet private weak var locateButton: UIButton!
  @IBOutlet private weak var zoomInButton: UIButton!
  @IBOutlet private weak var zoomOutButton: UIButton!
  @IBOutlet private weak var sheetButton: UIButton!
  @IBOutlet private weak var previewButton: UIButton!
  @IBOutlet private weak var startButton: UIButton!

  // 장소 상세의 이름과 주소 라벨 태그입니다.
  private let placeNameTag = 6101
  private let addressTag = 6102

  override func awakeFromNib() {
    super.awakeFromNib()
    self.hidesBottomBarWhenPushed = true
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    self.styleScreen()
    self.renderExampleRoute()
    self.renderZoomButtons()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    let isStandalone = self.navigationController == nil
    self.standaloneBackControl.isHidden = !isStandalone
    self.standaloneBackHeight.constant = isStandalone ? 44 : 0
    self.navigationController?.setNavigationBarHidden(false, animated: animated)
    self.renderDestination()
  }

  private func renderDestination() {
    let detailView = self.sourcePlaceDetail?.viewIfLoaded
    let nameLabel = detailView?.viewWithTag(self.placeNameTag) as? UILabel
    let addressLabel = detailView?.viewWithTag(self.addressTag) as? UILabel
    self.destinationNameLabel.text = nameLabel?.text ?? "선택한 장소"
    let address = addressLabel?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
    let availableAddress = address.flatMap { $0.isEmpty ? nil : $0 }
    self.destinationAddressLabel.text = availableAddress ?? "주소 정보 없음"
  }

  private var sourcePlaceDetail: PlaceDetailViewController? {
    if let stack = self.navigationController?.viewControllers,
      let index = stack.firstIndex(where: { $0 === self }),
      index > 0 {
      return stack[index - 1] as? PlaceDetailViewController
    }
    return self.presentingViewController as? PlaceDetailViewController
  }

  private func styleScreen() {
    self.view.backgroundColor = DirectionsPalette.paper
    self.addressCard.backgroundColor = DirectionsPalette.surface
    self.addressCard.layer.cornerRadius = 18
    self.routePanel.backgroundColor = DirectionsPalette.paper
    self.routePanel.layer.cornerRadius = 24
    self.routePanel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]

    self.mapNoteLabel.backgroundColor = DirectionsPalette.surface.withAlphaComponent(0.92)
    self.mapNoteLabel.layer.cornerRadius = 8
    self.mapNoteLabel.clipsToBounds = true
    self.routeSummaryLabel.accessibilityTraits.insert(.header)

    self.setIcon("location", title: "내 위치 확인", on: self.locateButton, tint: .systemBlue)
    self.setIcon("plus", title: "예시 지도 확대", on: self.zoomInButton)
    self.setIcon("minus", title: "예시 지도 축소", on: self.zoomOutButton)

    var start = UIButton.Configuration.filled()
    start.title = "안내 시작"
    start.baseBackgroundColor = DirectionsPalette.buttonGreen
    start.baseForegroundColor = .white
    start.cornerStyle = .large
    self.startButton.configuration = start
    self.renderSheetButton()
  }

  private func setIcon(
    _ symbol: String,
    title: String,
    on button: UIButton,
    tint: UIColor = .label
  ) {
    var configuration = UIButton.Configuration.filled()
    configuration.image = UIImage(systemName: symbol)
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: 17,
      weight: .semibold
    )
    configuration.baseBackgroundColor = DirectionsPalette.surface
    configuration.baseForegroundColor = tint
    configuration.cornerStyle = .medium
    button.configuration = configuration
    button.accessibilityLabel = title
  }

  private func renderSheetButton() {
    let collapsed = self.routeContent.isHidden
    var configuration = UIButton.Configuration.plain()
    configuration.title = collapsed ? "경로 안내 펼치기" : "경로 안내 접기"
    configuration.image = UIImage(systemName: collapsed ? "chevron.up" : "chevron.down")
    configuration.imagePlacement = .top
    configuration.imagePadding = 3
    configuration.baseForegroundColor = .secondaryLabel
    self.sheetButton.configuration = configuration
    self.sheetButton.accessibilityValue = collapsed ? "접힘" : "펼쳐짐"
  }

  private func renderExampleRoute() {
    self.routeSummaryLabel.text = "예시 약 5분 · 300m"
    self.stepsLabel.isHidden = false
    self.mapView.showsRoute = true

    var configuration = UIButton.Configuration.bordered()
    configuration.title = "미리보기"
    configuration.cornerStyle = .large
    configuration.baseForegroundColor = DirectionsPalette.textGreen
    configuration.background.strokeColor = DirectionsPalette.textGreen
    configuration.background.strokeWidth = 1
    self.previewButton.configuration = configuration
  }

  private func renderZoomButtons() {
    self.zoomOutButton.isEnabled = self.mapView.zoomLevel > 0
    self.zoomInButton.isEnabled = self.mapView.zoomLevel < WalkingDirectionsPreviewMapView.maxZoom
  }

  @IBAction private func goBack() {
    self.dismiss(animated: true)
  }

  @IBAction private func toggleSheet() {
    self.routeContent.isHidden.toggle()
    self.renderSheetButton()
  }

  @IBAction private func showPreviewUnavailable() {
    let alert = UIAlertController(
      title: "아직은 준비중입니다.",
      message: nil,
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }

  @IBAction private func zoomIn() {
    self.mapView.zoomLevel += 1
    self.renderZoomButtons()
  }

  @IBAction private func zoomOut() {
    self.mapView.zoomLevel -= 1
    self.renderZoomButtons()
  }

  @IBAction private func locate() {
    self.showLocationUnavailable()
  }

  @IBAction private func startDirections() {
    self.showLocationUnavailable()
  }

  private func showLocationUnavailable() {
    let alert = UIAlertController(
      title: "현재 위치를 확인할 수 없어요.",
      message: "도보 안내를 시작하려면 출발 위치가 필요해요.",
      preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}

final class WalkingDirectionsPreviewMapView: UIView {
  static let maxZoom = 2

  var zoomLevel = 0 { didSet { self.setNeedsDisplay() } }
  var showsRoute = false { didSet { self.setNeedsDisplay() } }

  override func awakeFromNib() {
    super.awakeFromNib()
    self.contentMode = .redraw
    self.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
      (view: WalkingDirectionsPreviewMapView, _) in
      view.setNeedsDisplay()
    }
  }

  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext() else { return }

    let dark = self.traitCollection.userInterfaceStyle == .dark
    (dark ? UIColor(white: 0.22, alpha: 1) : UIColor(red: 0.92, green: 0.90,
                                                    blue: 0.83, alpha: 1)).setFill()
    context.fill(self.bounds)
    let scale = max(self.bounds.width / 400, self.bounds.height / 780)
      * (1 + CGFloat(self.zoomLevel) * 0.18)
    context.translateBy(x: self.bounds.midX, y: self.bounds.midY)
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -200, y: -390)
    context.setLineJoin(.round)
    context.setLineCap(.round)

    let water = dark
      ? UIColor(red: 0.16, green: 0.29, blue: 0.33, alpha: 1)
      : UIColor(red: 0.78, green: 0.87, blue: 0.90, alpha: 1)
    let park = dark
      ? UIColor(red: 0.19, green: 0.28, blue: 0.18, alpha: 1)
      : UIColor(red: 0.82, green: 0.89, blue: 0.74, alpha: 1)
    water.setFill()
    self.path([(333, -500), (308, 174), (352, 403), (329, 594), (408, 791), (760, 1300),
               (760, -500)], closed: true).fill()
    park.setFill()
    self.path([(-60, 389), (61, 345), (98, 439), (40, 505), (-70, 517)], closed: true).fill()
    self.path([(219, 535), (263, 515), (304, 567), (273, 623), (215, 600)], closed: true).fill()

    let street = dark ? UIColor(white: 0.36, alpha: 1) : UIColor(white: 0.99, alpha: 1)
    street.setStroke()
    for offset in stride(from: -304, through: 960, by: 58) {
      let y = CGFloat(offset)
      let road = self.path([(-270, y + 145), (119, y + 15), (210, y), (320, y - 18)])
      road.lineWidth = 7
      road.stroke()
    }
    for offset in stride(from: -205, through: 224, by: 52) {
      let x = CGFloat(offset)
      let road = self.path([(x - 48, -420), (x + 42, 208), (x + 101, 402),
                            (x + 60, 607), (x + 25, 1280)])
      road.lineWidth = 7
      road.stroke()
    }
    let avenue = self.path([(-240, 650), (132, 509), (220, 468), (251, 389),
                            (211, 325), (257, 277), (243, 203), (180, -200)])
    (dark ? UIColor(white: 0.45, alpha: 1) : UIColor(red: 0.98, green: 0.92,
                                                    blue: 0.71, alpha: 1)).setStroke()
    avenue.lineWidth = 17
    avenue.stroke()
    street.setStroke()
    avenue.lineWidth = 10
    avenue.stroke()

    guard self.showsRoute else { return }
    let route = self.path([(132, 509), (220, 468), (251, 389), (211, 325), (257, 277), (243, 203)])
    DirectionsPalette.buttonGreen.setStroke()
    route.lineWidth = 7
    route.stroke()
    self.drawMarker(x: 132, y: 509, color: .systemBlue)
    self.drawMarker(x: 243, y: 203, color: .systemRed)
  }

  private func path(_ points: [(CGFloat, CGFloat)], closed: Bool = false) -> UIBezierPath {
    let path = UIBezierPath()
    guard let first = points.first else { return path }
    path.move(to: CGPoint(x: first.0, y: first.1))
    for (x, y) in points.dropFirst() {
      path.addLine(to: CGPoint(x: x, y: y))
    }
    if closed { path.close() }
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    return path
  }

  private func drawMarker(x: CGFloat, y: CGFloat, color: UIColor) {
    let marker = UIBezierPath(ovalIn: CGRect(x: x - 8, y: y - 8, width: 16, height: 16))
    color.setFill()
    marker.fill()
    UIColor.white.setStroke()
    marker.lineWidth = 3
    marker.stroke()
  }
}

private enum DirectionsPalette {
  static let buttonGreen = UIColor(red: 0.29, green: 0.45, blue: 0.14, alpha: 1)
  static let textGreen = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.73, green: 0.84, blue: 0.59, alpha: 1)
      : DirectionsPalette.buttonGreen
  }
  static let surface = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.19, green: 0.21, blue: 0.17, alpha: 1)
      : UIColor(red: 1, green: 0.99, blue: 0.96, alpha: 1)
  }
  static let paper = UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0.13, green: 0.15, blue: 0.12, alpha: 1)
      : UIColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 1)
  }
}
