#if canImport(KakaoMapsSDK)
import UIKit

import KakaoMapsSDK

/// 카카오맵 SDK(`KakaoMapsSDK`)로 `MapDisplaying`을 구현한다.
final class KakaoMapDisplay: NSObject, MapDisplaying {
  // MARK: Constants

  private enum Identifier {
    static let viewName = "routusMapView"
    static let markerLayer = "markerLayer"
    static let currentLocationLayer = "currentLocationLayer"
    static let routeEndpointLayer = "routeEndpointLayer"
    static let routeLayer = "routeLayer"
    static let routeStyleSet = "routeStyleSet"
    static let markerStyle = "markerStyle"
    static let selectedMarkerStyle = "selectedMarkerStyle"
    static let currentLocationStyle = "currentLocationStyle"
    static let originStyle = "originStyle"
    static let destinationStyle = "destinationStyle"
    static let currentLocationPoi = "currentLocationPoi"
    static let originPoi = "originPoi"
    static let destinationPoi = "destinationPoi"
    static let routeID = "walkingRoute"
  }

  private enum Metric {
    /// 카메라 이동 직후에 들어온 탭은 이동 제스처의 일부로 보고 무시한다.
    static let tapAfterCameraMoveInterval: TimeInterval = 0.4
    /// 마커 탭과 지도 탭이 연달아 들어오면 마커 탭을 우선하기 위해 기다리는 시간.
    static let blankTapDelay: TimeInterval = 0.15
    static let fitMaximumLevel = 17
  }

  // MARK: Properties

  weak var delegate: MapDisplayingDelegate?

  private static var isSDKInitialized = false

  private var viewContainer: KMViewContainer?
  private var controller: KMController?
  private var kakaoMap: KakaoMap?
  private var isActive = false
  private var pendingContent = MapContent()
  private var appliedContent = MapContent()
  private var pendingCamera: (camera: MapCamera, animated: Bool)?
  private var pendingFit: [Coordinate]?
  private var markerPois: [String: Poi] = [:]
  private var lastCameraMoveDate = Date.distantPast
  private var lastMarkerTapDate = Date.distantPast
  private var pendingBlankTap: DispatchWorkItem?

  init(appKey: String) {
    super.init()
    if !Self.isSDKInitialized {
      SDKInitializer.InitSDK(appKey: appKey)
      Self.isSDKInitialized = true
    }
  }

  deinit {
    self.pendingBlankTap?.cancel()
    self.controller?.pauseEngine()
    self.controller?.resetEngine()
  }

  // MARK: MapDisplaying

  func attach(to containerView: UIView) {
    let mapView = KMViewContainer()
    mapView.translatesAutoresizingMaskIntoConstraints = false
    containerView.addSubview(mapView)
    NSLayoutConstraint.activate([
      mapView.topAnchor.constraint(equalTo: containerView.topAnchor),
      mapView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
      mapView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
      mapView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor)
    ])
    self.viewContainer = mapView

    let controller = KMController(viewContainer: mapView)
    controller.delegate = self
    controller.prepareEngine()
    self.controller = controller
  }

  func setActive(_ isActive: Bool) {
    self.isActive = isActive
    if isActive {
      self.controller?.activateEngine()
    } else {
      self.controller?.pauseEngine()
    }
  }

  func apply(_ content: MapContent) {
    self.pendingContent = content
    self.flushPendingContent()
  }

  func moveCamera(to camera: MapCamera, animated: Bool) {
    guard let map = self.kakaoMap else {
      self.pendingCamera = (camera, animated)
      return
    }
    let target = MapPoint(longitude: camera.center.longitude, latitude: camera.center.latitude)
    let update = CameraUpdate.make(target: target, zoomLevel: camera.zoomLevel, mapView: map)
    if animated {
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

  func fit(_ coordinates: [Coordinate]) {
    guard let map = self.kakaoMap else {
      self.pendingFit = coordinates
      return
    }
    guard coordinates.count >= 2 else {
      return
    }
    let points = coordinates.map { MapPoint(longitude: $0.longitude, latitude: $0.latitude) }
    let update = CameraUpdate.make(
      area: AreaRect(points: points),
      levelLimit: Metric.fitMaximumLevel
    )
    map.moveCamera(update)
  }

  // MARK: Private - 내용 반영

  private func flushPendingContent() {
    guard let map = self.kakaoMap else {
      return
    }
    let content = self.pendingContent
    guard content != self.appliedContent else {
      return
    }
    self.applyMarkers(content.markers, to: map)
    self.applyCurrentLocation(content.currentLocation, to: map)
    self.applyRoute(content.route, to: map)
    self.appliedContent = content
  }

  private func applyMarkers(_ markers: [MapMarker], to map: KakaoMap) {
    guard let layer = map.getLabelManager().getLabelLayer(layerID: Identifier.markerLayer) else {
      return
    }
    let previous = Dictionary(
      self.appliedContent.markers.map { ($0.id, $0) },
      uniquingKeysWith: { _, latest in latest }
    )
    let next = Dictionary(markers.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

    // 사라진 마커만 제거한다.
    let removedIDs = previous.keys.filter { next[$0] == nil }
    if !removedIDs.isEmpty {
      layer.removePois(poiIDs: Array(removedIDs))
      removedIDs.forEach { self.markerPois[$0] = nil }
    }

    for marker in markers {
      let styleID = marker.isSelected ? Identifier.selectedMarkerStyle : Identifier.markerStyle
      if let existing = self.markerPois[marker.id] {
        if previous[marker.id]?.isSelected != marker.isSelected {
          existing.changeStyle(styleID: styleID)
        }
        continue
      }
      let options = PoiOptions(styleID: styleID, poiID: marker.id)
      options.clickable = true
      options.rank = marker.isSelected ? 1 : 0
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
    let options = PoiOptions(
      styleID: Identifier.currentLocationStyle,
      poiID: Identifier.currentLocationPoi
    )
    let position = MapPoint(longitude: coordinate.longitude, latitude: coordinate.latitude)
    layer.addPoi(option: options, at: position)?.show()
  }

  private func applyRoute(_ route: MapRoutePath?, to map: KakaoMap) {
    guard route != self.appliedContent.route else {
      return
    }
    let routeManager = map.getRouteManager()
    let endpointLayer = map.getLabelManager().getLabelLayer(
      layerID: Identifier.routeEndpointLayer
    )
    routeManager.getRouteLayer(layerID: Identifier.routeLayer)?.clearAllRoutes()
    endpointLayer?.clearAllItems()

    guard let route = route else {
      return
    }

    self.addEndpoint(
      styleID: Identifier.originStyle,
      poiID: Identifier.originPoi,
      coordinate: route.origin,
      layer: endpointLayer
    )
    self.addEndpoint(
      styleID: Identifier.destinationStyle,
      poiID: Identifier.destinationPoi,
      coordinate: route.destination,
      layer: endpointLayer
    )

    guard let points = route.points, points.count >= 2,
          let routeLayer = routeManager.getRouteLayer(layerID: Identifier.routeLayer)
    else {
      return
    }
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

  private func addEndpoint(
    styleID: String,
    poiID: String,
    coordinate: Coordinate,
    layer: LabelLayer?
  ) {
    let options = PoiOptions(styleID: styleID, poiID: poiID)
    let position = MapPoint(longitude: coordinate.longitude, latitude: coordinate.latitude)
    layer?.addPoi(option: options, at: position)?.show()
  }

  // MARK: Private - 스타일과 레이어

  private func prepareStylesAndLayers(on map: KakaoMap) {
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
      Identifier.originStyle,
      image: MapMarkerImageFactory.routeEnd(
        symbolName: "circle.circle.fill",
        color: Palette.origin,
        pointSize: 30
      ),
      anchor: CGPoint(x: 0.5, y: 0.5),
      to: labelManager
    )
    self.addPoiStyle(
      Identifier.destinationStyle,
      image: MapMarkerImageFactory.routeEnd(
        symbolName: "flag.circle.fill",
        color: Palette.selectedMarker,
        pointSize: 40
      ),
      anchor: CGPoint(x: 0.5, y: 0.5),
      to: labelManager
    )

    self.addLabelLayer(Identifier.routeEndpointLayer, zOrder: 10_002, to: labelManager)
    self.addLabelLayer(Identifier.markerLayer, zOrder: 10_003, to: labelManager)
    self.addLabelLayer(Identifier.currentLocationLayer, zOrder: 10_004, to: labelManager)

    let routeManager = map.getRouteManager()
    let style = RouteStyle(styles: [
      PerLevelRouteStyle(
        width: 14,
        color: Palette.route,
        strokeWidth: 3,
        strokeColor: .white,
        level: 0
      )
    ])
    routeManager.addRouteStyleSet(
      RouteStyleSet(styleID: Identifier.routeStyleSet, styles: [style])
    )
    _ = routeManager.addRouteLayer(layerID: Identifier.routeLayer, zOrder: 10_001)
  }

  private func addPoiStyle(
    _ styleID: String,
    image: UIImage,
    anchor: CGPoint,
    to labelManager: LabelManager
  ) {
    let icon = PoiIconStyle(symbol: image, anchorPoint: anchor)
    let style = PoiStyle(styleID: styleID, styles: [PerLevelPoiStyle(iconStyle: icon, level: 0)])
    labelManager.addPoiStyle(style)
  }

  private func addLabelLayer(_ layerID: String, zOrder: Int, to labelManager: LabelManager) {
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

  private func currentCamera(of map: KakaoMap) -> MapCamera {
    let rect = map.viewRect
    let center = map.getPosition(CGPoint(x: rect.midX, y: rect.midY)).wgsCoord
    return MapCamera(
      center: Coordinate(latitude: center.latitude, longitude: center.longitude),
      zoomLevel: map.zoomLevel
    )
  }

  private func scheduleBlankTap() {
    self.pendingBlankTap?.cancel()
    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self else {
        return
      }
      self.delegate?.mapDisplayDidTapBlankArea(self)
    }
    self.pendingBlankTap = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + Metric.blankTapDelay, execute: workItem)
  }

  private enum Palette {
    static let marker = UIColor(red: 0.29, green: 0.50, blue: 0.22, alpha: 1)
    static let selectedMarker = UIColor(red: 0.89, green: 0.35, blue: 0.20, alpha: 1)
    static let origin = UIColor(red: 0.10, green: 0.55, blue: 0.97, alpha: 1)
    static let route = UIColor(red: 0.29, green: 0.50, blue: 0.22, alpha: 0.95)
  }
}

// MARK: - MapControllerDelegate

extension KakaoMapDisplay: MapControllerDelegate {
  func addViews() {
    let position = MapPoint(
      longitude: MapCamera.defaultCenter.longitude,
      latitude: MapCamera.defaultCenter.latitude
    )
    let info = MapviewInfo(
      viewName: Identifier.viewName,
      defaultPosition: position,
      defaultLevel: MapCamera.defaultZoomLevel
    )
    self.controller?.addView(info)
  }

  func addViewSucceeded(_ viewName: String, viewInfoName: String) {
    guard let map = self.controller?.getView(viewName) as? KakaoMap else {
      return
    }
    map.eventDelegate = self
    map.viewRect = self.viewContainer?.bounds ?? .zero
    self.kakaoMap = map
    self.prepareStylesAndLayers(on: map)

    if let pending = self.pendingCamera {
      self.moveCamera(to: pending.camera, animated: false)
      self.pendingCamera = nil
    }
    self.flushPendingContent()
    if let coordinates = self.pendingFit {
      self.fit(coordinates)
      self.pendingFit = nil
    }
    if self.isActive {
      self.controller?.activateEngine()
    }
    self.delegate?.mapDisplayDidBecomeReady(self)
  }

  func containerDidResized(_ size: CGSize) {
    self.kakaoMap?.viewRect = CGRect(origin: .zero, size: size)
  }

  func authenticationFailed(_ errorCode: Int, desc: String) {
    self.delegate?.mapDisplay(
      self,
      didFailWith: "카카오맵 인증에 실패했어요. 네이티브 앱 키와 번들 ID 등록을 확인해 주세요. (\(errorCode))"
    )
  }
}

// MARK: - KakaoMapEventDelegate

extension KakaoMapDisplay: KakaoMapEventDelegate {
  func kakaoMapDidTapped(kakaoMap: KakaoMap, point: CGPoint) {
    let now = Date()
    guard now.timeIntervalSince(self.lastCameraMoveDate) > Metric.tapAfterCameraMoveInterval,
          now.timeIntervalSince(self.lastMarkerTapDate) > Metric.blankTapDelay
    else {
      return
    }
    self.scheduleBlankTap()
  }

  func poiDidTapped(kakaoMap: KakaoMap, layerID: String, poiID: String, position: MapPoint) {
    guard layerID == Identifier.markerLayer else {
      return
    }
    self.lastMarkerTapDate = Date()
    self.pendingBlankTap?.cancel()
    self.delegate?.mapDisplay(self, didTapMarkerWith: poiID)
  }

  func cameraWillMove(kakaoMap: KakaoMap, by: MoveBy) {
    self.lastCameraMoveDate = Date()
    self.pendingBlankTap?.cancel()
  }

  func cameraDidStopped(kakaoMap: KakaoMap, by: MoveBy) {
    self.lastCameraMoveDate = Date()
    self.delegate?.mapDisplay(self, didStopMovingCameraTo: self.currentCamera(of: kakaoMap))
  }
}
#endif
