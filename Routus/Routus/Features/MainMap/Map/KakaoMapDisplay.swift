#if canImport(KakaoMapsSDK)
import UIKit

import KakaoMapsSDK

/// 카카오맵 SDK(`KakaoMapsSDK`)로 `MapDisplaying`을 구현한다.
final class KakaoMapDisplay: NSObject, MapDisplaying {
  // MARK: Constants

  /// 카카오맵 레이어, 스타일, POI를 구분하는 ID를 모아 둔다.
  private enum Identifier {
    /// 카카오맵 뷰의 이름.
    static let viewName = "routusMapView"
    /// 장소 마커를 올리는 레이블 레이어 ID.
    static let markerLayer = "markerLayer"
    /// 현재 위치 점을 올리는 레이블 레이어 ID.
    static let currentLocationLayer = "currentLocationLayer"
    /// 출발지와 도착지 마커를 올리는 레이블 레이어 ID.
    static let routeEndpointLayer = "routeEndpointLayer"
    /// 경로선을 올리는 경로 레이어 ID.
    static let routeLayer = "routeLayer"
    /// 경로선 스타일 세트 ID.
    static let routeStyleSet = "routeStyleSet"
    /// 일반 장소 마커 스타일 ID.
    static let markerStyle = "markerStyle"
    /// 선택된 장소 마커 스타일 ID.
    static let selectedMarkerStyle = "selectedMarkerStyle"
    /// 현재 위치 점 스타일 ID.
    static let currentLocationStyle = "currentLocationStyle"
    /// 길안내에서 출발 지점에 표시할 핀 스타일입니다.
    static let departurePin = "departurePin"
    /// 길안내에서 도착 지점에 표시할 핀 스타일입니다.
    static let arrivalPin = "arrivalPin"
    /// 현재 위치 점 POI의 ID.
    static let currentLocationPoi = "currentLocationPoi"
    /// 출발지 마커 POI의 ID.
    static let originPoi = "originPoi"
    /// 도착지 마커 POI의 ID.
    static let destinationPoi = "destinationPoi"
    /// 도보 경로선의 ID.
    static let routeID = "walkingRoute"
  }

  /// 화면 배치와 애니메이션에 쓰는 수치 상수를 모아 둔다.
  private enum Metric {
    /// 카메라 이동 직후에 들어온 탭은 이동 제스처의 일부로 보고 무시한다.
    static let tapAfterCameraMoveInterval: TimeInterval = 0.4
    /// 마커 탭과 지도 탭이 연달아 들어오면 마커 탭을 우선하기 위해 기다리는 시간.
    static let blankTapDelay: TimeInterval = 0.15
    /// 경로에 맞춰 확대할 때 허용하는 최대 확대 수준.
    static let fitMaximumLevel = 20
    /// 안내 시작과 전체 경로 복귀 시 건물 단위로 확대되지 않도록 제한하는 단계다.
    static let guidanceMaximumLevel = 17
  }

  // MARK: Properties

  /// 지도 이벤트를 전달받는 대상.
  weak var delegate: MapDisplayingDelegate?

  /// 카카오맵 SDK를 이미 초기화했는지 여부.
  private static var isSDKInitialized = false

  /// 카카오맵을 그리는 컨테이너 뷰.
  private var viewContainer: KMViewContainer?
  /// 카카오맵 엔진을 제어하는 컨트롤러.
  private var controller: KMController?
  /// 엔진 준비 후 생기는 카카오맵 뷰. 준비 전에는 nil이다.
  private var kakaoMap: KakaoMap?
  /// 지도 렌더링을 켜야 하는 상태인지 여부.
  private var isActive = false
  /// 지도 준비 전에 받아 둔 그릴 내용.
  private var pendingContent = MapContent()
  /// 지도에 실제로 반영한 내용.
  private var appliedContent = MapContent()
  /// 지도 준비 전에 받아 둔 카메라 이동 요청.
  private var pendingCamera: (camera: MapCamera, animated: Bool)?
  /// 지도 준비 전에 받은 경로 표시 범위다.
  private var pendingFit: WalkingViewport?
  /// 장소 ID별로 지도에 올린 마커 POI.
  private var markerPois: [String: Poi] = [:]
  /// 카메라가 마지막으로 움직인 시각.
  private var lastCameraMoveDate = Date.distantPast
  /// 마커를 마지막으로 탭한 시각.
  private var lastMarkerTapDate = Date.distantPast
  /// 마커 탭과 구분하려고 지연시킨 빈 곳 탭 작업.
  private var pendingBlankTap: DispatchWorkItem?

  /// 카카오맵 SDK를 한 번만 초기화하고 표시 객체를 만든다.
  ///
  /// - Parameter appKey: 카카오 네이티브 앱 키.
  init(appKey: String) {
    super.init()
    if !Self.isSDKInitialized {
      SDKInitializer.InitSDK(appKey: appKey)
      Self.isSDKInitialized = true
    }
  }

  /// 빈 곳 탭 대기를 취소하고 지도 엔진을 정리한다.
  deinit {
    self.pendingBlankTap?.cancel()
    self.controller?.pauseEngine()
    self.controller?.resetEngine()
  }

  // MARK: MapDisplaying

  /// 지도 엔진이 허용하는 최소와 최대 확대 단계를 전달한다.
  var zoomRange: ClosedRange<Int> {
    guard let map = self.kakaoMap else { return 0...0 }
    return map.cameraMinLevel...map.cameraMaxLevel
  }

  /// 컨테이너 뷰 안에 카카오맵 뷰를 붙이고 엔진을 준비한다.
  ///
  /// - Parameter containerView: 지도를 붙일 컨테이너 뷰.
  func attach(to containerView: UIView) {
    /// 카카오맵을 그릴 컨테이너 뷰.
    let mapView = KMViewContainer()
    mapView.translatesAutoresizingMaskIntoConstraints = false
    containerView.addSubview(mapView)
    NSLayoutConstraint.activate(
      [
        mapView.topAnchor.constraint(equalTo: containerView.topAnchor),
        mapView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
        mapView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
        mapView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor)
      ]
    )
    self.viewContainer = mapView

    /// 컨테이너 뷰에 연결한 카카오맵 컨트롤러.
    let controller = KMController(viewContainer: mapView)
    controller.delegate = self
    controller.prepareEngine()
    self.controller = controller
  }

  /// 지도 엔진의 렌더링을 켜거나 끈다.
  ///
  /// - Parameter isActive: 렌더링을 켤지 여부.
  func setActive(_ isActive: Bool) {
    self.isActive = isActive
    if isActive {
      self.controller?.activateEngine()
      self.flushPendingContent()
    } else {
      self.controller?.pauseEngine()
    }
  }

  /// 지도에 그릴 내용을 받아 준비가 되면 반영한다.
  ///
  /// - Parameter content: 지도에 그릴 내용.
  func apply(_ content: MapContent) {
    self.pendingContent = content
    self.flushPendingContent()
  }

  /// 카메라를 이동한다. 지도가 준비되기 전이면 요청을 보관한다.
  ///
  /// - Parameters:
  ///   - camera: 지도 카메라.
  ///   - animated: 애니메이션을 적용할지 여부.
  func moveCamera(to camera: MapCamera, animated: Bool) {
    guard let map = self.kakaoMap else {
      self.pendingFit = nil
      self.pendingCamera = (camera, animated)
      return
    }
    /// 카메라가 이동할 지도 지점.
    let target = MapPoint(longitude: camera.center.longitude, latitude: camera.center.latitude)
    /// 확대 단계만 바뀔 때에는 지도 엔진의 현재 회전각과 기울기를 그대로 둔다.
    let update: CameraUpdate
    if !map.viewRect.isEmpty, map.rotationAngle == camera.rotation,
      self.currentCamera(of: map).center == camera.center {
      update = CameraUpdate.make(zoomLevel: camera.zoomLevel, mapView: map)
    } else {
      update = CameraUpdate.make(
        target: target,
        zoomLevel: camera.zoomLevel,
        rotation: camera.rotation,
        tilt: 0,
        mapView: map
      )
    }
    if animated {
      /// 카메라 애니메이션 옵션.
      let options = CameraAnimationOptions(
        autoElevation: false,
        consecutive: false,
        durationInMillis: 300
      )
      map.animateCamera(cameraUpdate: update, options: options)
    } else {
      map.moveCamera(update)
    }
  }

  /// 길찾기에서는 여백을 줄이고 안내 지도에서는 전체 경로가 들어오도록 범위를 맞춘다.
  ///
  /// - Parameter viewport: 북쪽을 위로 두고 계산한 표시 범위다.
  func fit(_ viewport: WalkingViewport) {
    guard let map = self.kakaoMap, let bounds = self.viewContainer?.bounds, !bounds.isEmpty else {
      self.pendingCamera = nil
      self.pendingFit = viewport
      return
    }
    if map.viewRect != bounds {
      map.viewRect = bounds
    }
    /// 경로 범위의 가로세로 폭을 나타내는 기준점이다.
    let points = viewport.bounds.map { MapPoint(longitude: $0.longitude, latitude: $0.latitude) }
    if viewport.mode == .guidance {
      /// 출발·도착 핀과 경로의 모든 굴곡, 상하단 여백을 포함하는 지도 영역이다.
      let area = AreaRect(points: points)
      /// 전체 경로에만 적용하고 사용자의 확대 조작에는 적용하지 않는 상한이다.
      let limit = min(map.cameraMaxLevel, Metric.guidanceMaximumLevel)
      map.moveCamera(CameraUpdate.make(area: area, levelLimit: limit))
      return
    }
    /// 표시 가능한 가장 가까운 확대 단계다.
    let maximum = min(map.cameraMaxLevel, Metric.fitMaximumLevel)
    /// 모든 경로가 보일 때까지 한 단계씩 축소한다.
    var level = maximum
    while level > map.cameraMinLevel && !map.canShow(mapPoints: points, atLevel: level) {
      level -= 1
    }
    /// 정수 확대 단계 사이에서 경로와 핀 여백까지 들어가는 카메라 높이다.
    let height = self.fittedHeight(on: map, points: points, level: level, maximum: maximum)
    /// 상하단 카드와 오른쪽 버튼을 고려한 지도 중심이다.
    let target = MapPoint(longitude: viewport.center.longitude, latitude: viewport.center.latitude)
    /// 중간 확대 단계로 이동하는 과정이 보이지 않도록 한 번에 적용한다.
    let position = CameraPosition(target: target, height: height, rotation: 0, tilt: 0)
    map.moveCamera(CameraUpdate.make(cameraPosition: position))
  }

  /// 전체 경로가 들어가는 가장 작은 화면 비율을 찾아 정수 확대 단계의 여백을 줄인다.
  ///
  /// - Parameters:
  ///   - map: 표시 범위와 카메라 높이를 확인할 지도다.
  ///   - points: 경로와 여백을 포함한 지도 범위의 두 모서리다.
  ///   - level: 두 모서리를 모두 표시할 수 있는 확대 단계다.
  ///   - maximum: 전체 경로를 표시할 때 허용하는 최대 확대 단계다.
  /// - Returns: 두 확대 단계 사이에서 경로를 자르지 않는 카메라 높이다.
  private func fittedHeight(
    on map: KakaoMap,
    points: [MapPoint],
    level: Int,
    maximum: Int
  ) -> Double {
    /// 현재 단계에서 지도 전체를 표시하는 높이다.
    let height = map.heightAtLevel(level)
    guard level < maximum, height > 0 else { return height }
    /// 다음 확대 단계에 해당하는 최소 화면 비율이다.
    var lower = map.heightAtLevel(level + 1) / height
    /// 경로 전체가 들어가는 것으로 확인된 화면 비율이다.
    var upper = 1.0
    /// 카메라를 움직이지 않고 표시 가능 여부만 확인할 지도 영역이다.
    let rect = map.viewRect
    for _ in 0..<7 {
      /// 현재 확인할 화면 비율이다.
      let ratio = (lower + upper) / 2
      /// 화면 중심을 유지하면서 같은 비율로 줄인 검사 영역이다.
      let area = rect.insetBy(dx: rect.width * (1 - ratio) / 2, dy: rect.height * (1 - ratio) / 2)
      if map.canShow(mapPoints: points, atLevel: level, inRect: area) {
        upper = ratio
      } else {
        lower = ratio
      }
    }
    return height * upper
  }

  // MARK: Private - 내용 반영

  /// 보관해 둔 내용을 지도에 반영한다.
  private func flushPendingContent() {
    guard self.isActive, let map = self.kakaoMap else { return }
    /// 지도에 반영할 내용.
    let content = self.pendingContent
    if content.route?.points != nil, content.route == self.appliedContent.route {
      /// 엔진 재개 후 기존 선이 사라졌다면 같은 좌표로 다시 그린다.
      let layer = map.getRouteManager().getRouteLayer(layerID: Identifier.routeLayer)
      if layer?.getRoute(routeID: Identifier.routeID) == nil {
        self.appliedContent.route = nil
      }
    }
    guard content != self.appliedContent else { return }
    self.applyMarkers(content.markers, to: map)
    self.applyCurrentLocation(content.currentLocation, to: map)
    self.applyRoute(content.route, to: map)
    self.appliedContent = content
  }

  /// 마커를 변경분만 반영한다. 사라진 마커는 지우고 선택이 바뀐 마커는 스타일을 바꾼다.
  ///
  /// - Parameters:
  ///   - markers: 반영할 마커 목록.
  ///   - map: 반영할 대상 카카오맵.
  private func applyMarkers(_ markers: [MapMarker], to map: KakaoMap) {
    guard let layer = map.getLabelManager().getLabelLayer(layerID: Identifier.markerLayer) else {
      return
    }
    /// 이전에 반영한 마커를 ID로 찾는 사전.
    let previous = Dictionary(
      self.appliedContent.markers.map { ($0.id, $0) },
      uniquingKeysWith: { _, latest in latest }
    )
    /// 새로 반영할 마커를 ID로 찾는 사전.
    let next = Dictionary(markers.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

    // 사라진 마커만 제거한다.
    /// 지도에서 지울 마커 ID 목록.
    let removedIDs = previous.keys.filter { next[$0] == nil }
    if !removedIDs.isEmpty {
      layer.removePois(poiIDs: Array(removedIDs))
      removedIDs.forEach { self.markerPois[$0] = nil }
    }

    for marker in markers {
      /// 마커에 적용할 스타일 ID.
      let styleID = marker.isSelected ? Identifier.selectedMarkerStyle : Identifier.markerStyle
      if let existing = self.markerPois[marker.id] {
        if previous[marker.id]?.isSelected != marker.isSelected {
          existing.changeStyle(styleID: styleID)
        }
        continue
      }
      /// 마커 POI 생성 옵션.
      let options = PoiOptions(styleID: styleID, poiID: marker.id)
      options.clickable = true
      options.rank = marker.isSelected ? 1 : 0
      /// 마커를 올릴 지도 지점.
      let position = MapPoint(
        longitude: marker.coordinate.longitude,
        latitude: marker.coordinate.latitude
      )
      if let poi = layer.addPoi(option: options, at: position) {
        poi.show()
        self.markerPois[marker.id] = poi
      }
    }
  }

  /// 현재 위치 점을 지도에 올리거나 지운다.
  ///
  /// - Parameters:
  ///   - coordinate: 현재 위치. 없으면 지운다.
  ///   - map: 반영할 대상 카카오맵.
  private func applyCurrentLocation(_ coordinate: Coordinate?, to map: KakaoMap) {
    guard coordinate != self.appliedContent.currentLocation,
          let layer = map.getLabelManager().getLabelLayer(
            layerID: Identifier.currentLocationLayer
          )
    else {
      return
    }
    layer.clearAllItems()
    guard let coordinate = coordinate else {
      return
    }
    /// 현재 위치 점 POI 생성 옵션.
    let options = PoiOptions(
      styleID: Identifier.currentLocationStyle,
      poiID: Identifier.currentLocationPoi
    )
    /// 현재 위치 점을 올릴 지도 지점.
    let position = MapPoint(longitude: coordinate.longitude, latitude: coordinate.latitude)
    layer.addPoi(option: options, at: position)?.show()
  }

  /// 경로가 바뀌면 선과 양쪽 핀을 교체하고 위치 이동 중에는 유지한다.
  ///
  /// - Parameters:
  ///   - route: 지도에 보관할 경로다. nil이면 경로를 제거한다.
  ///   - map: 경로를 표시하는 카카오맵이다.
  private func applyRoute(_ route: MapRoutePath?, to map: KakaoMap) {
    guard route != self.appliedContent.route else { return }
    /// 경로선 레이어를 관리하는 지도 객체다.
    let manager = map.getRouteManager()
    /// 엔진이 이전 레이어를 제거한 경우 다시 등록한다.
    let routeLayer = manager.getRouteLayer(layerID: Identifier.routeLayer)
      ?? manager.addRouteLayer(layerID: Identifier.routeLayer, zOrder: 10_001)
    /// 출발과 도착 풍선 핀을 보관하는 레이어다.
    let endpointLayer = map.getLabelManager().getLabelLayer(
      layerID: Identifier.routeEndpointLayer
    )
    routeLayer?.visible = true
    endpointLayer?.visible = true

    routeLayer?.clearAllRoutes()
    endpointLayer?.clearAllItems()

    guard let route = route else {
      return
    }

    self.addEndpoint(
      styleID: Identifier.departurePin,
      poiID: Identifier.originPoi,
      coordinate: route.origin,
      layer: endpointLayer
    )
    self.addEndpoint(
      styleID: Identifier.arrivalPin,
      poiID: Identifier.destinationPoi,
      coordinate: route.destination,
      layer: endpointLayer
    )

    guard let points = route.points, points.count >= 2, let routeLayer else { return }
    /// 경로선 생성 옵션.
    let options = RouteOptions(
      routeID: Identifier.routeID,
      styleID: Identifier.routeStyleSet,
      zOrder: 0
    )
    options.segments = [
      RouteSegment(
        points: points.map { MapPoint(longitude: $0.longitude, latitude: $0.latitude) },
        styleIndex: 0
      )
    ]
    routeLayer.addRoute(option: options)?.show()
  }

  /// 출발지 또는 도착지 마커를 지도에 올린다.
  ///
  /// - Parameters:
  ///   - styleID: 적용할 스타일 ID.
  ///   - poiID: 마커 POI의 ID.
  ///   - coordinate: 마커를 올릴 좌표.
  ///   - layer: 마커를 올릴 레이블 레이어.
  private func addEndpoint(
    styleID: String,
    poiID: String,
    coordinate: Coordinate,
    layer: LabelLayer?
  ) {
    /// 출발지 또는 도착지 마커 POI 생성 옵션.
    let options = PoiOptions(styleID: styleID, poiID: poiID)
    /// 마커를 올릴 지도 지점.
    let position = MapPoint(longitude: coordinate.longitude, latitude: coordinate.latitude)
    layer?.addPoi(option: options, at: position)?.show()
  }

  // MARK: Private - 스타일과 레이어

  /// 마커 스타일, 레이블 레이어, 경로 스타일을 만든다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도 표시 객체.
  private func prepareStylesAndLayers(on map: KakaoMap) {
    /// 마커 스타일과 레이어를 관리하는 레이블 관리자.
    let labelManager = map.getLabelManager()

    self.addPoiStyle(
      Identifier.markerStyle,
      image: MapMarkerImageFactory.pin(color: Palette.marker, pointSize: 34),
      anchor: CGPoint(x: 0.5, y: 0.9),
      to: labelManager
    )
    self.addPoiStyle(
      Identifier.selectedMarkerStyle,
      image: MapMarkerImageFactory.pin(color: Palette.selectedMarker, pointSize: 46),
      anchor: CGPoint(x: 0.5, y: 0.9),
      to: labelManager
    )
    self.addPoiStyle(
      Identifier.currentLocationStyle,
      image: MapMarkerImageFactory.currentLocationDot(diameter: 22),
      anchor: CGPoint(x: 0.5, y: 0.5),
      to: labelManager
    )
    self.addPoiStyle(
      Identifier.departurePin,
      image: self.routePin(
        title: "출발",
        color: UIColor(red: 0.09, green: 0.55, blue: 0.3, alpha: 1)
      ),
      anchor: CGPoint(x: 0.5, y: 1),
      to: labelManager
    )
    self.addPoiStyle(
      Identifier.arrivalPin,
      image: self.routePin(
        title: "도착",
        color: UIColor(red: 0.88, green: 0.23, blue: 0.16, alpha: 1)
      ),
      anchor: CGPoint(x: 0.5, y: 1),
      to: labelManager
    )

    self.addLabelLayer(Identifier.routeEndpointLayer, zOrder: 10_002, to: labelManager)
    self.addLabelLayer(Identifier.markerLayer, zOrder: 10_003, to: labelManager)
    self.addLabelLayer(Identifier.currentLocationLayer, zOrder: 10_004, to: labelManager)

    /// 경로선 스타일과 레이어를 관리하는 경로 관리자.
    let routeManager = map.getRouteManager()
    /// 미리보기와 실시간 안내에 공통으로 쓰는 파란 경로선과 흰색 방향 표시다.
    let style = RouteStyle(
      styles: [
        PerLevelRouteStyle(
          width: 24,
          color: UIColor(red: 0.18, green: 0.42, blue: 0.95, alpha: 1),
          strokeWidth: 4,
          strokeColor: UIColor(red: 0.09, green: 0.25, blue: 0.61, alpha: 1),
          level: 0,
          patternIndex: 0
        )
      ]
    )
    /// 모든 도보 경로에 적용할 단일 스타일 묶음이다.
    let styles = RouteStyleSet(styleID: Identifier.routeStyleSet, styles: [style])
    /// 출발지에서 목적지 방향으로 반복되는 화살표입니다.
    let arrow = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in
      /// 경로선 위에 그릴 화살촉의 윤곽입니다.
      let path = UIBezierPath()
      path.move(to: CGPoint(x: 1, y: 7))
      path.addLine(to: CGPoint(x: 4, y: 1))
      path.addLine(to: CGPoint(x: 7, y: 7))
      path.addLine(to: CGPoint(x: 4, y: 5.5))
      path.close()
      UIColor.white.withAlphaComponent(0.85).setFill()
      path.fill()
    }
    styles.addPattern(
      RoutePattern(pattern: arrow, distance: 48, symbol: nil, pinStart: false, pinEnd: false)
    )
    routeManager.addRouteStyleSet(styles)
    _ = routeManager.addRouteLayer(layerID: Identifier.routeLayer, zOrder: 10_001)
  }

  /// 핀의 뾰족한 끝을 경로 좌표에 맞추고 원 안에 지점의 역할을 적습니다.
  ///
  /// - Parameters:
  ///   - title: 핀에 표시할 출발 또는 도착 문구입니다.
  ///   - color: 출발과 도착을 구분하는 배경색입니다.
  /// - Returns: 지도 좌표 위에 표시할 핀 이미지입니다.
  private func routePin(title: String, color: UIColor) -> UIImage {
    return UIGraphicsImageRenderer(size: CGSize(width: 44, height: 54)).image { _ in
      /// 원형 머리와 아래쪽 꼭짓점을 연결한 핀의 외곽선입니다.
      let pin = UIBezierPath()
      pin.addArc(
        withCenter: CGPoint(x: 22, y: 22),
        radius: 20,
        startAngle: 0.22 * .pi,
        endAngle: 0.78 * .pi,
        clockwise: false
      )
      pin.addLine(to: CGPoint(x: 22, y: 52))
      pin.close()
      color.setFill()
      pin.fill()
      UIColor.white.setStroke()
      pin.lineWidth = 2
      pin.lineJoinStyle = .round
      pin.stroke()

      /// 지도 배경과 무관하게 읽을 수 있도록 색을 고정한 글자입니다.
      let label = NSAttributedString(
        string: title,
        attributes: [
          .font: UIFont.systemFont(ofSize: 13, weight: .bold),
          .foregroundColor: UIColor.white
        ]
      )
      label.draw(at: CGPoint(x: 22 - label.size().width / 2, y: 22 - label.size().height / 2))
    }
  }

  /// 이미지 하나로 이루어진 마커 스타일을 등록한다.
  ///
  /// - Parameters:
  ///   - styleID: 적용할 스타일 ID.
  ///   - image: 마커에 쓸 이미지.
  ///   - anchor: 이미지에서 좌표에 맞출 기준점. 0~1 비율이다.
  ///   - labelManager: 레이블 관리자.
  private func addPoiStyle(
    _ styleID: String,
    image: UIImage,
    anchor: CGPoint,
    to labelManager: LabelManager
  ) {
    /// 마커 아이콘의 이미지와 기준점 설정.
    let icon = PoiIconStyle(symbol: image, anchorPoint: anchor)
    /// 마커 스타일. 아이콘 설정을 확대 수준별로 묶는다.
    let style = PoiStyle(styleID: styleID, styles: [PerLevelPoiStyle(iconStyle: icon, level: 0)])
    labelManager.addPoiStyle(style)
  }

  /// 겹침 경쟁 없이 모두 표시하는 레이블 레이어를 등록한다.
  ///
  /// - Parameters:
  ///   - layerID: 레이블 레이어 ID.
  ///   - zOrder: 레이어의 겹침 순서. 클수록 위에 그려진다.
  ///   - labelManager: 레이블 관리자.
  private func addLabelLayer(_ layerID: String, zOrder: Int, to labelManager: LabelManager) {
    /// 레이블 레이어 생성 옵션.
    let options = LabelLayerOptions(
      layerID: layerID,
      competitionType: .none,
      competitionUnit: .poi,
      orderType: .rank,
      zOrder: zOrder
    )
    _ = labelManager.addLabelLayer(option: options)
  }

  // MARK: Private - 카메라

  /// 지도 중앙 지점과 확대 수준으로 현재 카메라를 만든다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도 표시 객체.
  /// - Returns: 지도 중앙의 좌표와 확대 수준, 위쪽을 향한 실제 방위각이다.
  private func currentCamera(of map: KakaoMap) -> MapCamera {
    /// 지도 뷰의 영역.
    let rect = map.viewRect
    /// 지도 뷰 중앙에 해당하는 지리 좌표.
    let center = map.getPosition(CGPoint(x: rect.midX, y: rect.midY)).wgsCoord
    return MapCamera(
      center: Coordinate(latitude: center.latitude, longitude: center.longitude),
      zoomLevel: map.zoomLevel,
      rotation: map.rotationAngle
    )
  }

  /// 마커 탭이 이어서 들어오지 않으면 빈 곳 탭을 전달하도록 예약한다.
  private func scheduleBlankTap() {
    self.pendingBlankTap?.cancel()
    /// 잠시 뒤 빈 곳 탭을 전달할 작업.
    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self else {
        return
      }
      self.delegate?.mapDisplayDidTapBlankArea(self)
    }
    self.pendingBlankTap = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + Metric.blankTapDelay, execute: workItem)
  }

  /// 검색 결과 마커에 쓰는 색상을 모아 둔다.
  private enum Palette {
    /// 일반 장소 마커 색.
    static let marker = UIColor(red: 0.29, green: 0.50, blue: 0.22, alpha: 1)
    /// 선택된 장소의 마커 색이다.
    static let selectedMarker = UIColor(red: 0.89, green: 0.35, blue: 0.20, alpha: 1)
  }
}

// MARK: - MapControllerDelegate

/// 카카오맵 엔진의 준비와 인증 결과를 처리한다.
extension KakaoMapDisplay: MapControllerDelegate {
  /// 엔진이 준비되면 기본 위치에 지도 뷰를 추가한다.
  func addViews() {
    /// 최초 화면에서 요청한 위치를 사용해 기본 지역을 거쳐 이동하지 않는다.
    let center = self.pendingFit?.center ?? self.pendingCamera?.camera.center
      ?? MapCamera.defaultCenter
    /// 지도의 초기 중심 지점.
    let position = MapPoint(
      longitude: center.longitude,
      latitude: center.latitude
    )
    /// 지도 뷰 생성 정보.
    let info = MapviewInfo(
      viewName: Identifier.viewName,
      defaultPosition: position,
      defaultLevel: self.pendingCamera?.camera.zoomLevel ?? MapCamera.defaultZoomLevel
    )
    self.controller?.addView(info)
  }

  /// 지도 뷰가 만들어지면 스타일과 레이어를 만들고 보관한 내용을 반영한다.
  ///
  /// - Parameters:
  ///   - viewName: 지도 뷰 이름.
  ///   - viewInfoName: 지도 뷰 정보 이름.
  func addViewSucceeded(_ viewName: String, viewInfoName: String) {
    guard let map = self.controller?.getView(viewName) as? KakaoMap else {
      return
    }
    map.eventDelegate = self
    map.viewRect = self.viewContainer?.bounds ?? .zero
    self.kakaoMap = map
    self.appliedContent = MapContent()
    self.markerPois.removeAll()
    self.prepareStylesAndLayers(on: map)

    if let pending = self.pendingCamera {
      self.moveCamera(to: pending.camera, animated: false)
      self.pendingCamera = nil
    }
    if let viewport = self.pendingFit {
      self.pendingFit = nil
      self.fit(viewport)
    }
    if self.isActive {
      self.controller?.activateEngine()
    }
    self.flushPendingContent()
    self.delegate?.mapDisplayDidBecomeReady(self)
  }

  /// 컨테이너 크기가 바뀌면 지도 뷰 영역도 맞춘다.
  ///
  /// - Parameter size: 새 크기.
  func containerDidResized(_ size: CGSize) {
    self.kakaoMap?.viewRect = CGRect(origin: .zero, size: size)
    if let viewport = self.pendingFit {
      self.pendingFit = nil
      self.fit(viewport)
    }
  }

  /// 카카오맵 인증 실패를 화면에 알린다.
  ///
  /// - Parameters:
  ///   - errorCode: 카카오맵 인증 오류 코드.
  ///   - desc: 인증 오류 설명.
  func authenticationFailed(_ errorCode: Int, desc: String) {
    self.delegate?.mapDisplay(
      self,
      didFailWith: "카카오맵 인증에 실패했어요. 네이티브 앱 키와 번들 ID 등록을 확인해 주세요. (\(errorCode))"
    )
  }
}

// MARK: - KakaoMapEventDelegate

/// 카카오맵의 탭과 카메라 이동 이벤트를 처리한다.
extension KakaoMapDisplay: KakaoMapEventDelegate {
  /// 카메라 이동이나 마커 탭 직후가 아니면 빈 곳 탭으로 예약한다.
  ///
  /// - Parameters:
  ///   - kakaoMap: 이벤트가 발생한 카카오맵.
  ///   - point: 탭한 화면 좌표.
  func kakaoMapDidTapped(kakaoMap: KakaoMap, point: CGPoint) {
    /// 탭이 들어온 현재 시각.
    let now = Date()
    guard now.timeIntervalSince(self.lastCameraMoveDate) > Metric.tapAfterCameraMoveInterval,
          now.timeIntervalSince(self.lastMarkerTapDate) > Metric.blankTapDelay
    else {
      return
    }
    self.scheduleBlankTap()
  }

  /// 장소 마커 탭을 화면에 전달한다.
  ///
  /// - Parameters:
  ///   - kakaoMap: 이벤트가 발생한 카카오맵.
  ///   - layerID: 레이블 레이어 ID.
  ///   - poiID: 마커 POI의 ID.
  ///   - position: 탭한 지도 위치.
  func poiDidTapped(kakaoMap: KakaoMap, layerID: String, poiID: String, position: MapPoint) {
    guard layerID == Identifier.markerLayer else {
      return
    }
    self.lastMarkerTapDate = Date()
    self.pendingBlankTap?.cancel()
    self.delegate?.mapDisplay(self, didTapMarkerWith: poiID)
  }

  /// 카메라가 움직이기 시작하면 대기 중인 빈 곳 탭을 취소한다.
  ///
  /// - Parameters:
  ///   - kakaoMap: 이벤트가 발생한 카카오맵.
  ///   - by: 카메라 이동의 원인.
  func cameraWillMove(kakaoMap: KakaoMap, by: MoveBy) {
    self.lastCameraMoveDate = Date()
    self.pendingBlankTap?.cancel()
    if by != .notUserAction {
      self.delegate?.mapDisplayWillMoveByUser(self)
    }
  }

  /// 카메라가 멈추면 현재 카메라를 화면에 전달한다.
  ///
  /// - Parameters:
  ///   - kakaoMap: 이벤트가 발생한 카카오맵.
  ///   - by: 카메라 이동의 원인.
  func cameraDidStopped(kakaoMap: KakaoMap, by: MoveBy) {
    self.lastCameraMoveDate = Date()
    self.delegate?.mapDisplay(self, didStopMovingCameraTo: self.currentCamera(of: kakaoMap))
  }
}
#endif
