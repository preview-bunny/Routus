#if canImport(KakaoMapsSDK)
import UIKit

import KakaoMapsSDK

/// 카카오맵 SDK(`KakaoMapsSDK`)로 `MapDisplaying`을 구현한다.
final class KakaoMapDisplay: NSObject {
  // MARK: Constants

  /// 카카오맵 레이어, 스타일, POI를 구분하는 ID를 모아 둔다.
  private enum Identifier {
    /// 카카오맵 뷰의 이름이다.
    static let viewName = "routusMapView"
    /// 장소 마커를 올리는 레이블 레이어 ID다.
    static let markerLayer = "markerLayer"
    /// 현재 위치 점을 올리는 레이블 레이어 ID다.
    static let currentLocationLayer = "currentLocationLayer"
    /// 도착 핀을 올리는 레이블 레이어 ID다.
    static let arrivalLayer = "arrivalLayer"
    /// 내 위치 점 앞에 출발 핀을 올리는 레이블 레이어 ID다.
    static let departureLayer = "departureLayer"
    /// 일반 장소 마커 스타일 ID다.
    static let markerStyle = "markerStyle"
    /// 선택된 장소 마커 스타일 ID다.
    static let selectedMarkerStyle = "selectedMarkerStyle"
    /// 현재 위치 점 스타일 ID다.
    static let currentLocationStyle = "currentLocationStyle"
    /// 길안내에서 출발 지점에 표시할 핀 스타일입니다.
    static let departurePin = "departurePin"
    /// 회전한 화살표를 포함한 출발 핀의 첫 번째 스타일 ID다.
    static let departureArrow = "departureArrow"
    /// 기존 화살표를 교체하는 동안 사용하는 두 번째 스타일 ID다.
    static let alternateDepartureArrow = "alternateDepartureArrow"
    /// 길안내에서 도착 지점에 표시할 핀 스타일입니다.
    static let arrivalPin = "arrivalPin"
    /// 현재 위치 점 POI의 ID다.
    static let currentLocationPoi = "currentLocationPoi"
    /// 출발지 마커 POI의 ID다.
    static let originPoi = "originPoi"
    /// 도착지 마커 POI의 ID다.
    static let destinationPoi = "destinationPoi"
  }

  /// 화면 배치와 애니메이션에 쓰는 수치 상수를 모아 둔다.
  private enum Metric {
    /// 카메라 이동 직후에 들어온 탭은 이동 제스처의 일부로 보고 무시한다.
    static let tapAfterCameraMoveInterval: TimeInterval = 0.4
    /// 마커 탭과 지도 탭이 연달아 들어오면 마커 탭을 우선하기 위해 기다리는 시간이다.
    static let blankTapDelay: TimeInterval = 0.15

    /// 길찾기 핀의 끝을 지도 좌표에 맞출 이미지 내부의 상대 위치다.
    static let routePinAnchor = CGPoint(x: 0.5, y: MapMarkerImageFactory.pinTipRatio)
    /// 장소 상세와 같은 핀 배율로 출발 화살표의 위치와 크기를 맞춘다.
    static let routePinScale = MapMarkerImageFactory.routePinScale
    /// 원본 출발 핀 에셋의 위쪽에서 원형 머리 중심까지의 거리(포인트)다.
    static let departurePinHeadY: CGFloat = 19.5
  }

  // MARK: Properties

  /// 지도 이벤트를 전달받는 대상이다.
  weak var delegate: MapDisplayingDelegate?

  /// 메인 지도와 상세 및 길찾기가 앱 실행 중 하나의 설정 서비스를 공유한다.
  private static let bootstrapper: MapSDKBootstrapper = {
    /// 스킴 입력 오류도 화면 연결 후 기존 지도 오류 경로로 전달한다.
    let service = Result { try MapConfigurationService.development() }
    return MapSDKBootstrapper(
      load: { try await service.get().nativeAppKey() },
      initialize: { SDKInitializer.InitSDK(appKey: $0) }
    )
  }()

  /// 설정 조회 중 화면이 바뀌면 마지막으로 연결한 컨테이너만 사용한다.
  private weak var host: UIView?
  /// 이 지도에서 공유 초기화 완료를 기다리는 작업이다.
  private var preparation: Task<Void, Never>?
  /// 보이는 지도에서 엔진이 응답하지 않을 때 재시도를 허용한다.
  private var timeout: Task<Void, Never>?

  /// 카카오맵을 그리는 컨테이너 뷰다.
  private var viewContainer: KMViewContainer?
  /// 카카오맵 엔진을 제어하는 컨트롤러다.
  private var controller: KMController?
  /// 엔진 준비 후 생기는 카카오맵 뷰. 준비 전에는 nil이다.
  private var kakaoMap: KakaoMap?
  /// 지도 렌더링을 켜야 하는 상태인지 나타낸다.
  private var isActive = false

  /// 지도 준비 전에 받아 둔 표시 내용이다.
  private var pendingContent = MapContent()
  /// 지도에 실제로 반영한 내용이다.
  private var appliedContent = MapContent()

  /// 새 경로가 이전 안내의 렌더링 상태를 재사용하지 않도록 구분하는 레이어 ID다.
  private var routeLayerID = "routeLayer-" + UUID().uuidString
  /// 각 지도 엔진에 독립적으로 등록할 경로 스타일 ID다.
  private let routeStyleID = "routeStyleSet-" + UUID().uuidString
  /// 위치 갱신 때 좌표를 다시 계산하지 않고 확인할 표시선 목록이다.
  private var routeLines: [MapRoutePath.Line] = []

  /// 지도에 등록한 현재 위치 화살표의 10도 단위 화면 방향이다.
  private var headingStyles: Set<Int> = []
  /// 현재 위치 마커에 마지막으로 적용한 스타일이다.
  private var currentLocationStyleID = Identifier.currentLocationStyle

  /// 출발 핀에 적용한 화살표의 회전각(라디안)이다.
  private var departureArrowRotation: Double?
  /// 회전한 화살표가 포함된 출발 핀의 스타일 ID다.
  private var departureArrowStyleID: String?

  /// 지도 준비 전에 받아 둔 카메라 이동 요청이다.
  private var pendingCamera: (camera: MapCamera, animated: Bool)?
  /// 직접 지도 조작을 시작하기 전까지 화면 크기에 맞춰 유지할 전체 경로다.
  private var overview: WalkingViewport?

  /// 현재 지도에서 실제로 표시한 장소 핀 스타일만 등록한다.
  private var placeStyles: Set<String> = []
  /// 장소 ID별로 지도에 올린 마커 POI다.
  private var markerPois: [String: Poi] = [:]

  /// 카메라가 마지막으로 움직인 시각이다.
  private var lastCameraMoveDate = Date.distantPast
  /// 마커를 마지막으로 탭한 시각이다.
  private var lastMarkerTapDate = Date.distantPast
  /// 마커 탭과 구분하려고 지연시킨 빈 곳 탭 작업이다.
  private var pendingBlankTap: DispatchWorkItem?

  /// 이 화면의 대기와 빈 곳 탭을 취소하고 지도 엔진을 정리한다.
  deinit {
    self.preparation?.cancel()
    self.timeout?.cancel()
    self.pendingBlankTap?.cancel()
    self.controller?.pauseEngine()
    self.controller?.resetEngine()
  }
}

/// 지도 엔진을 준비하고 지도 상태와 카메라를 화면에 반영한다.
extension KakaoMapDisplay: MapDisplaying {
  /// 지도 엔진이 허용하는 최소와 최대 확대 단계를 전달한다.
  var zoomRange: ClosedRange<Int> {
    guard let map = self.kakaoMap else { return 0...0 }

    return map.cameraMinLevel...map.cameraMaxLevel
  }

  /// 상세에서 미리 시작한 엔진은 지도 레이어를 준비한 뒤 일시 정지한다.
  func prepareEngine() {
    guard self.controller == nil, self.preparation == nil else { return }

    self.preparation = Task { [weak self] in
      do {
        try await Self.bootstrapper.prepare()

        guard let self else { return }

        self.preparation = nil
        self.startEngine()
      } catch {
        guard let self, !Task.isCancelled else { return }

        self.preparation = nil
        self.fail((error as? MapConfigurationError)?.mapMessage ?? "지도 설정을 불러오지 못했어요.")
      }
    }
  }

  /// SDK 초기화 이후에만 지도 뷰와 엔진을 생성한다.
  private func startEngine() {
    /// 길찾기 사전 준비라면 화면에 붙이지 않고 엔진만 시작한다.
    let mapView = KMViewContainer()
    self.viewContainer = mapView
    mapView.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
      [weak self] (_: KMViewContainer, _: UITraitCollection) in
      guard let self, let map = self.kakaoMap else { return }

      self.applyMarkers(self.appliedContent.markers, to: map, refreshingTheme: true)
    }
    if let host = self.host {
      self.install(mapView, in: host)
    }
    /// 지도마다 독립적으로 렌더링하는 엔진이다.
    let controller = KMController(viewContainer: mapView)
    self.controller = controller
    controller.delegate = self
    controller.prepareEngine()
    if self.isActive || self.host == nil {
      controller.activateEngine()
      self.waitForMap()
    }
  }

  /// 마지막 화면에 지도를 연결하거나 실패한 엔진을 다시 준비한다.
  ///
  /// - Parameter containerView: 현재 지도를 표시할 영역이다.
  func attach(to containerView: UIView) {
    self.host = containerView
    guard
      let mapView = self.viewContainer
    else {
      self.prepareEngine()
      return
    }
    guard mapView.superview !== containerView else { return }

    /// 길찾기에서 미리 준비된 지도는 새 화면에 즉시 준비 완료를 알린다.
    let prepared = mapView.superview == nil && self.kakaoMap != nil
    if mapView.superview != nil, self.kakaoMap != nil {
      self.overview = nil
    }
    self.install(mapView, in: containerView)
    if prepared {
      self.delegate?.mapDisplayDidBecomeReady(self)
    }
  }

  /// 경로가 그려진 지도를 새 화면에서도 그대로 사용한다.
  ///
  /// - Parameters:
  ///   - mapView: 준비 중이거나 표시 중인 카카오 지도 뷰다.
  ///   - containerView: 지도가 채울 컨테이너다.
  private func install(_ mapView: KMViewContainer, in containerView: UIView) {
    mapView.removeFromSuperview()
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
  }

  /// 설정 조회가 끝난 후 엔진 응답만 최대 15초 기다린다.
  private func waitForMap() {
    guard self.controller != nil, self.kakaoMap == nil, self.timeout == nil else { return }

    self.timeout = Task { [weak self] in
      // 대기 취소는 아래에서 작업 상태를 확인해 처리한다.
      try? await Task.sleep(for: .seconds(15))

      guard !Task.isCancelled else { return }

      self?.fail("지도 준비 시간이 초과됐어요.")
    }
  }

  /// 지도 엔진의 렌더링을 켜거나 끈다.
  ///
  /// - Parameter isActive: 렌더링을 켤지 여부.
  func setActive(_ isActive: Bool) {
    self.isActive = isActive
    if isActive {
      self.controller?.activateEngine()
      self.waitForMap()
      self.flushPendingContent()
    } else {
      self.timeout?.cancel()
      self.timeout = nil
      self.controller?.pauseEngine()
    }
  }

  /// 스크롤로 드러난 지도 영역을 카메라 이동 없이 다시 그린다.
  func refreshVisibleMap() {
    guard self.isActive else { return }

    self.kakaoMap?.refresh()
  }

  /// 지도에 그릴 내용을 받아 준비가 되면 반영한다.
  ///
  /// - Parameter content: 지도에 그릴 내용.
  func apply(_ content: MapContent) {
    if content.route != self.pendingContent.route {
      self.overview = nil
    }
    self.pendingContent = content
    self.flushPendingContent()
  }

  /// 카메라를 이동한다. 지도가 준비되기 전이면 요청을 보관한다.
  ///
  /// - Parameters:
  ///   - camera: 지도 카메라.
  ///   - animated: 애니메이션을 적용할지 여부.
  func moveCamera(to camera: MapCamera, animated: Bool) {
    self.overview = nil
    guard
      let map = self.kakaoMap
    else {
      self.pendingCamera = (camera, animated)
      return
    }

    /// 카메라가 이동할 지도 지점이다.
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
      /// 카메라 애니메이션 옵션이다.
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

  /// 두 핀과 전체 경로가 여백 안에 들어오도록 지도 범위를 맞춘다.
  ///
  /// - Parameter viewport: 북쪽을 위로 두고 계산한 표시 범위다.
  func fit(_ viewport: WalkingViewport) {
    self.pendingCamera = nil
    self.overview = viewport
    guard let size = self.viewContainer?.bounds.size else { return }

    self.fitOverview(in: size)
  }

  /// 지도 엔진에 실제 크기를 반영한 뒤 여백과 경로 전체가 들어가는 확대 단계를 선택한다.
  ///
  /// - Parameter size: 지도 컨테이너의 크기(포인트)다.
  private func fitOverview(in size: CGSize) {
    guard
      let map = self.kakaoMap,
      let overview = self.overview,
      size.width > 0,
      size.height > 0
    else {
      return
    }

    /// 최종 화면 크기로 다시 계산한 경로 범위다.
    let viewport = overview.resized(to: size)
    self.overview = viewport
    if map.viewRect.size != size {
      map.viewRect = CGRect(origin: .zero, size: size)
    }

    /// 양 끝의 핀과 모든 우회 구간, 패널 여백을 포함하는 두 모서리다.
    let points = viewport.bounds.map { MapPoint(longitude: $0.longitude, latitude: $0.latitude) }
    /// 전체 경로를 표시할 때만 적용하는 확대 상한이다.
    var level = min(map.cameraMaxLevel, viewport.maximumLevel)
    while level > map.cameraMinLevel && !map.canShow(mapPoints: points, atLevel: level) {
      level -= 1
    }

    /// 두 모서리를 기준으로 한 번 더 전체 범위를 맞춘다.
    let area = AreaRect(points: points)
    map.moveCamera(CameraUpdate.make(area: area, levelLimit: level))
  }

  // MARK: Private - 내용 반영

  /// 보관해 둔 내용을 지도에 반영한다.
  private func flushPendingContent() {
    guard self.isActive, let map = self.kakaoMap else { return }

    /// 지도에 반영할 내용이다.
    let content = self.pendingContent
    if content.route == self.appliedContent.route {
      self.restoreRouteLines(on: map)
    }
    guard content != self.appliedContent else { return }

    self.applyMarkers(content.markers, to: map)
    self.applyCurrentLocation(content, to: map)
    self.applyRoute(content.route, to: map)
    self.appliedContent = content
  }

  /// 마커를 변경분만 반영하고 핀 종류나 선택 상태가 바뀌면 스타일을 갱신한다.
  ///
  /// - Parameters:
  ///   - markers: 반영할 마커 목록.
  ///   - map: 반영할 대상 카카오맵.
  ///   - refreshingTheme: 모드 전환으로 선택된 마커 이미지를 다시 적용할지 나타낸다.
  private func applyMarkers(
    _ markers: [MapMarker],
    to map: KakaoMap,
    refreshingTheme: Bool = false
  ) {
    guard
      let layer = map.getLabelManager().getLabelLayer(layerID: Identifier.markerLayer)
    else {
      return
    }

    /// 이전에 반영한 마커를 ID로 찾는 사전이다.
    let previous = Dictionary(
      self.appliedContent.markers.map { ($0.id, $0) },
      uniquingKeysWith: { _, latest in latest }
    )

    /// 새로 반영할 마커를 ID로 찾는 사전이다.
    let next = Dictionary(markers.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

    // 사라진 마커만 제거한다.
    /// 지도에서 지울 마커 ID 목록이다.
    let removedIDs = previous.keys.filter { next[$0] == nil }
    if !removedIDs.isEmpty {
      layer.removePois(poiIDs: Array(removedIDs))
      removedIDs.forEach { self.markerPois[$0] = nil }
    }

    /// 지도에 실제 적용된 화면 모드다.
    let traits = self.viewContainer?.traitCollection ?? .current

    for marker in markers {
      /// 선택한 핀만 다크 모드용 외곽선을 적용한다.
      let highlighted = marker.isSelected && traits.userInterfaceStyle == .dark
      /// 마커에 적용할 스타일 ID다.
      let styleID = self.placeStyleID(pin: marker.pin, isSelected: marker.isSelected)
        + (highlighted ? "-sage" : "")
        + (marker.number.map { "-\($0)" } ?? "")

      if self.placeStyles.insert(styleID).inserted {
        /// 길찾기에서는 사용하지 않는 장소 핀 이미지를 첫 표시 시점에만 만든다.
        let style = MapMarkerImageFactory.placeMarker(
          pin: marker.pin,
          style: marker.isSelected ? .selected : .normal
        )

        /// 번호가 있는 추천은 카테고리 대신 번호 심볼을 쓴다.
        let image = marker.number.flatMap { number in
          UIImage(systemName: "\(number).circle.fill")?
            .applyingSymbolConfiguration(.init(pointSize: marker.isSelected ? 30 : 24))?
            .withTintColor(
              marker.isSelected ? .systemOrange : .systemGreen,
              renderingMode: .alwaysOriginal
            )
        } ?? style.image

        self.addPoiStyle(
          styleID,
          image: highlighted ? MapMarkerImageFactory.highlight(image, traits: traits) : image,
          anchor: marker.number == nil ? style.anchor : CGPoint(x: 0.5, y: 0.5),
          to: map.getLabelManager()
        )
      }
      /// 동일한 장소 ID로 이전에 지도에 반영한 마커다.
      let previousMarker = previous[marker.id]
      if let existing = self.markerPois[marker.id] {
        if previousMarker?.coordinate != marker.coordinate {
          existing.moveAt(
            MapPoint(longitude: marker.coordinate.longitude, latitude: marker.coordinate.latitude),
            duration: 0
          )
        }
        if previousMarker?.number != marker.number || previousMarker?.pin != marker.pin
          || previousMarker?.isSelected != marker.isSelected
          || (refreshingTheme && marker.isSelected) {
          existing.changeStyle(styleID: styleID)
        }
        continue
      }

      /// 마커 POI 생성 옵션이다.
      let options = PoiOptions(styleID: styleID, poiID: marker.id)
      options.clickable = true
      options.rank = marker.isSelected ? 1 : 0

      /// 마커를 올릴 지도 지점이다.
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

  /// 현재 위치와 방향을 갱신하면서 기존 마커를 재사용한다.
  ///
  /// - Parameters:
  ///   - content: 표시할 위치와 기기 방향을 담은 상태다.
  ///   - map: 반영할 대상 카카오맵이다.
  private func applyCurrentLocation(_ content: MapContent, to map: KakaoMap) {
    /// 현재 위치 점과 방향 화살표를 표시할 레이블 레이어다.
    guard
      let layer = map
        .getLabelManager()
        .getLabelLayer(
          layerID: Identifier.currentLocationLayer
        )
    else {
      return
    }
    guard
      let coordinate = content.currentLocation
    else {
      if self.appliedContent.currentLocation != nil {
        layer.clearAllItems()
      }
      return
    }

    /// 현재 지도 회전각까지 반영한 마커 스타일이다.
    let styleID = self.locationStyle(for: content.heading, on: map)
    /// 현재 위치 점을 올릴 지도 지점이다.
    let position = MapPoint(longitude: coordinate.longitude, latitude: coordinate.latitude)
    if let poi = layer.getPoi(poiID: Identifier.currentLocationPoi) {
      if content.currentLocation != self.appliedContent.currentLocation {
        poi.moveAt(position, duration: 0)
      }
      if styleID != self.currentLocationStyleID {
        poi.changeStyle(styleID: styleID)
      }
    } else {
      /// 새 현재 위치 마커의 표시 옵션이다.
      let options = PoiOptions(styleID: styleID, poiID: Identifier.currentLocationPoi)
      layer.addPoi(option: options, at: position)?.show()
    }
    self.currentLocationStyleID = styleID
  }

  /// 기기 방향을 화면 위쪽 기준으로 변환해 등록된 스타일을 선택한다.
  ///
  /// - Parameters:
  ///   - heading: 북쪽 기준 기기 방향(라디안)이다.
  ///   - map: 현재 회전각을 가진 카카오맵이다.
  /// - Returns: 위치 마커에 적용할 스타일 ID다.
  private func locationStyle(for heading: Double?, on map: KakaoMap) -> String {
    guard let heading else { return Identifier.currentLocationStyle }

    /// 카카오맵의 회전각을 더하고 10도 단위로 반올림한 방향이다.
    let sector = Int(((heading + map.rotationAngle) * 18 / .pi).rounded())
    /// 방향 스타일 재사용을 위해 0에서 35 사이로 정규화한 값이다.
    let index = (sector % 36 + 36) % 36
    /// 해당 방향의 화살표 스타일 ID다.
    let styleID = Identifier.currentLocationStyle + String(index)
    if self.headingStyles.insert(index).inserted {
      self.addPoiStyle(
        styleID,
        image: MapMarkerImageFactory.currentLocationHeading(degrees: index * 10),
        anchor: CGPoint(x: 0.5, y: 0.5),
        to: map.getLabelManager()
      )
    }
    return styleID
  }

  /// 경로가 바뀌면 선과 양쪽 핀을 교체하고 위치 이동 중에는 유지한다.
  ///
  /// - Parameters:
  ///   - route: 지도에 보관할 경로다. nil이면 경로를 제거한다.
  ///   - map: 경로를 표시하는 카카오맵이다.
  private func applyRoute(_ route: MapRoutePath?, to map: KakaoMap) {
    guard route != self.appliedContent.route else { return }

    if !self.routeLines.isEmpty {
      // 선만 비운 레이어를 다시 쓰면 다음 안내에서 등록된 선이 보이지 않을 수 있다.
      map.getRouteManager().removeRouteLayer(layerID: self.routeLayerID)
      self.routeLayerID = "routeLayer-" + UUID().uuidString
    }
    self.routeLines = route?.lines ?? []

    if let route, let previous = self.appliedContent.route,
      previous.origin == route.origin, previous.destination == route.destination {
      // 핀은 유지하고 서버에서 도착한 경로선을 먼저 표시한다.
      self.restoreRouteLines(on: map)
      self.updateDepartureArrow(for: route, on: map)
      return
    }

    /// 출발·도착 핀 레이어와 스타일을 관리하는 지도 객체다.
    let labelManager = map.getLabelManager()
    /// 출발 핀을 현재 위치 점 앞에 표시하는 레이어다.
    let departureLayer = labelManager.getLabelLayer(layerID: Identifier.departureLayer)
    /// 도착 핀을 표시하는 레이어다.
    let arrivalLayer = labelManager.getLabelLayer(layerID: Identifier.arrivalLayer)
    departureLayer?.visible = true
    arrivalLayer?.visible = true

    departureLayer?.clearAllItems()
    arrivalLayer?.clearAllItems()
    if let styleID = self.departureArrowStyleID {
      labelManager.removePoiStyle(styleID)
    }
    self.departureArrowStyleID = nil
    self.departureArrowRotation = nil

    guard let route = route else { return }

    self.addEndpoint(
      styleID: Identifier.departurePin,
      poiID: Identifier.originPoi,
      coordinate: route.origin,
      layer: departureLayer
    )
    self.addEndpoint(
      styleID: Identifier.arrivalPin,
      poiID: Identifier.destinationPoi,
      coordinate: route.destination,
      layer: arrivalLayer
    )
    self.updateDepartureArrow(for: route, on: map)

    self.restoreRouteLines(on: map)
  }

  /// 엔진 재개와 카메라 이동 후 실선과 점선의 등록 및 표시 상태를 각각 확인한다.
  ///
  /// - Parameter map: 현재 활성화된 지도다.
  private func restoreRouteLines(on map: KakaoMap) {
    guard self.isActive, !self.routeLines.isEmpty else { return }

    /// 현재 지도에 속한 경로 관리자다.
    let manager = map.getRouteManager()
    /// 같은 경로에서만 재사용하는 실선과 점선 전용 레이어다.
    guard
      let layer = manager.getRouteLayer(layerID: self.routeLayerID)
        ?? manager.addRouteLayer(layerID: self.routeLayerID, zOrder: 10_001)
    else {
      return
    }

    if !layer.visible {
      layer.visible = true
    }

    for line in self.routeLines {
      /// 실선이 남아 있어도 점선은 별도로 사라질 수 있다.
      let existing = layer.getRoute(routeID: line.id)
      line.restore(visible: existing?.isShow) {
        /// 실선을 도착 보조선보다 위에 그리기 위한 표시 옵션이다.
        let options = RouteOptions(
          routeID: line.id,
          styleID: self.routeStyleID,
          zOrder: line.isConnection ? 0 : 1
        )

        options.segments = [
          RouteSegment(
            points: line.points.map { MapPoint(longitude: $0.longitude, latitude: $0.latitude) },
            styleIndex: line.isConnection ? 1 : 0
          )
        ]
        layer.addRoute(option: options) { route in
          if let route, !route.isShow {
            route.show()
          }
        }?.show()
      } show: {
        existing?.show()
      }
    }
  }

  /// 출발 핀의 화살표 방향을 현재 지도 방향에 맞춘다.
  ///
  /// - Parameters:
  ///   - route: 첫 보행 구간을 읽을 경로다.
  ///   - map: 출발 핀을 표시하는 지도다.
  private func updateDepartureArrow(for route: MapRoutePath, on map: KakaoMap) {
    /// 출발 핀 레이어와 화살표 스타일을 관리하는 객체다.
    let manager = map.getLabelManager()
    /// 출발 좌표를 그대로 둔 채 화살표 이미지만 회전할 각도(라디안)다.
    let rotation = route.departureArrowRotation(cameraRotation: map.rotationAngle)
    guard
      rotation != self.departureArrowRotation,
      let layer = manager.getLabelLayer(layerID: Identifier.departureLayer),
      let origin = layer.getPoi(poiID: Identifier.originPoi)
    else {
      return
    }

    /// 교체 후 해제할 이전 출발 화살표 스타일 ID다.
    let previousStyleID = self.departureArrowStyleID
    if let rotation {
      /// 기존 스타일을 사용하는 동안 새 이미지를 등록할 ID다.
      let styleID = previousStyleID == Identifier.departureArrow
        ? Identifier.alternateDepartureArrow
        : Identifier.departureArrow

      self.addPoiStyle(
        styleID,
        image: self.routePin(
          assetName: "route-pin-departure",
          color: Palette.departurePin,
          arrowRotation: rotation
        ),
        anchor: Metric.routePinAnchor,
        to: manager
      )
      origin.changeStyle(styleID: styleID)
      self.departureArrowStyleID = styleID
    } else {
      origin.changeStyle(styleID: Identifier.departurePin)
      self.departureArrowStyleID = nil
    }
    if let previousStyleID {
      manager.removePoiStyle(previousStyleID)
    }
    self.departureArrowRotation = rotation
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
    /// 출발지 또는 도착지 마커 POI 생성 옵션이다.
    let options = PoiOptions(styleID: styleID, poiID: poiID)
    /// 마커를 올릴 지도 지점이다.
    let position = MapPoint(longitude: coordinate.longitude, latitude: coordinate.latitude)
    layer?.addPoi(option: options, at: position)?.show()
  }

  // MARK: Private - 스타일과 레이어

  /// 마커 스타일과 레이블 레이어를 만든다.
  ///
  /// - Parameter map: 이벤트를 보낸 지도 표시 객체.
  private func prepareStylesAndLayers(on map: KakaoMap) {
    /// 마커 스타일과 레이어를 관리하는 레이블 관리자다.
    let labelManager = map.getLabelManager()

    self.addPoiStyle(
      Identifier.currentLocationStyle,
      image: MapMarkerImageFactory.currentLocationDot(diameter: 22),
      anchor: CGPoint(x: 0.5, y: 0.5),
      to: labelManager
    )

    self.addPoiStyle(
      Identifier.departurePin,
      image: self.routePin(
        assetName: "route-pin-departure",
        color: Palette.departurePin
      ),
      anchor: Metric.routePinAnchor,
      to: labelManager
    )

    self.addPoiStyle(
      Identifier.arrivalPin,
      image: self.routePin(
        assetName: "route-pin-arrival",
        color: UIColor(red: 0.88, green: 0.23, blue: 0.16, alpha: 1)
      ),
      anchor: Metric.routePinAnchor,
      to: labelManager
    )

    self.addLabelLayer(Identifier.arrivalLayer, zOrder: 10_002, to: labelManager)
    self.addLabelLayer(Identifier.markerLayer, zOrder: 10_003, to: labelManager)
    self.addLabelLayer(Identifier.currentLocationLayer, zOrder: 10_004, to: labelManager)
    self.addLabelLayer(Identifier.departureLayer, zOrder: 10_005, to: labelManager)
  }

  /// 지도마다 한 번만 실선과 점선 스타일을 등록한다.
  ///
  /// - Parameter map: 도보 경로를 표시할 지도다.
  private func prepareRouteStyles(on map: KakaoMap) {
    /// 경로선 스타일과 레이어를 관리하는 경로 관리자다.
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

    /// 방향 표시 없이 점만 반복하는 핀 연결선이다.
    let connection = RouteStyle(
      styles: [PerLevelRouteStyle(width: 12, color: .clear, level: 0, patternIndex: 1)]
    )

    /// 화살표가 있는 보행로와 점선 보조선의 스타일을 구분한다.
    let styles = RouteStyleSet(styleID: self.routeStyleID, styles: [style, connection])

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

    /// 밝은 도로와 어두운 지도 기호 위에서 모두 보이도록 흰 테두리를 넣은 점이다.
    let dot = UIGraphicsImageRenderer(size: CGSize(width: 6, height: 6)).image { context in
      UIColor.white.setFill()
      context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 6, height: 6))
      UIColor(red: 0.12, green: 0.32, blue: 0.75, alpha: 1).setFill()
      context.cgContext.fillEllipse(in: CGRect(x: 1, y: 1, width: 4, height: 4))
    }

    styles.addPattern(
      RoutePattern(pattern: dot, distance: 18, symbol: nil, pinStart: true, pinEnd: true)
    )
    routeManager.addRouteStyleSet(styles)
  }

  /// 카테고리와 선택 상태를 조합해 장소 마커 스타일 ID를 정한다.
  ///
  /// - Parameters:
  ///   - pin: 카테고리별 에셋이다. nil이면 기본 핀을 사용한다.
  ///   - isSelected: 사용자가 선택한 마커인지 여부다.
  /// - Returns: 카카오맵에 등록할 스타일 ID다.
  private func placeStyleID(pin: MapPlacePin?, isSelected: Bool) -> String {
    guard
      let pin
    else {
      return isSelected ? Identifier.selectedMarkerStyle : Identifier.markerStyle
    }

    return isSelected ? pin.rawValue + "Selected" : pin.rawValue
  }

  /// 출발·도착 핀 에셋을 화면에 표시할 크기로 그린다.
  ///
  /// - Parameters:
  ///   - assetName: 출발 또는 도착 핀 에셋의 이름이다.
  ///   - color: 대체 핀에 적용할 색이다.
  ///   - arrowRotation: 출발 핀 화살표의 회전각(라디안)이다. `nil`이면 표시하지 않는다.
  /// - Returns: 경로 끝점에 표시할 핀 이미지다.
  private func routePin(
    assetName: String,
    color: UIColor,
    arrowRotation: Double? = nil
  ) -> UIImage {
    /// 화면에 표시할 길찾기 핀의 한 변 길이(포인트)다.
    let side = MapMarkerImageFactory.routePinSide
    /// 길찾기 핀을 그릴 정사각형 영역이다.
    let imageRect = CGRect(x: 0, y: 0, width: side, height: side)

    /// 해당 경로 끝점의 핀 에셋이다.
    let image = UIImage(named: assetName)
      ?? MapMarkerImageFactory.pin(color: color, pointSize: side)

    return UIGraphicsImageRenderer(size: imageRect.size).image { context in
      image.draw(in: imageRect)
      if let arrowRotation, let arrow = UIImage(named: "route-pin-departure-arrow") {
        context.cgContext.saveGState()
        context.cgContext.translateBy(
          x: imageRect.midX,
          y: imageRect.minY + Metric.departurePinHeadY * Metric.routePinScale
        )
        context.cgContext.rotate(by: CGFloat(arrowRotation))
        context.cgContext.scaleBy(x: Metric.routePinScale, y: Metric.routePinScale)
        arrow.draw(at: CGPoint(x: -arrow.size.width / 2, y: -arrow.size.height / 2))
        context.cgContext.restoreGState()
      }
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
    /// 마커 아이콘의 이미지와 기준점 설정이다.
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
    /// 레이블 레이어 생성 옵션이다.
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
    /// 지도 뷰의 영역이다.
    let rect = map.viewRect
    /// 지도 뷰 중앙에 해당하는 지리 좌표다.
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

    /// 잠시 뒤 빈 곳 탭을 전달할 작업이다.
    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self else { return }

      self.delegate?.mapDisplayDidTapBlankArea(self)
    }

    self.pendingBlankTap = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + Metric.blankTapDelay, execute: workItem)
  }

  /// 길찾기 핀에 쓰는 색상을 모아 둔다.
  private enum Palette {
    /// 출발 핀의 연결선과 대체 이미지에 적용할 색이다.
    static let departurePin = UIColor(red: 0.09, green: 0.55, blue: 0.3, alpha: 1)
  }
}

// MARK: - MapControllerDelegate

/// 카카오맵 엔진의 준비와 인증 결과를 처리한다.
extension KakaoMapDisplay: MapControllerDelegate {
  /// 엔진이 준비되면 기본 위치에 지도 뷰를 추가한다.
  func addViews() {
    /// 최초 화면에서 요청한 위치를 사용해 기본 지역을 거쳐 이동하지 않는다.
    let center = self.overview?.center ?? self.pendingCamera?.camera.center
      ?? MapCamera.defaultCenter

    /// 지도의 초기 중심 지점이다.
    let position = MapPoint(
      longitude: center.longitude,
      latitude: center.latitude
    )

    /// 지도 뷰 생성 정보다.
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
    guard let map = self.controller?.getView(viewName) as? KakaoMap else { return }

    self.timeout?.cancel()
    self.timeout = nil
    map.eventDelegate = self
    map.viewRect = self.viewContainer?.bounds ?? .zero
    self.kakaoMap = map
    self.appliedContent = MapContent()
    self.routeLines = []
    self.headingStyles.removeAll()
    self.prepareRouteStyles(on: map)
    self.departureArrowRotation = nil
    self.departureArrowStyleID = nil
    self.markerPois.removeAll()
    self.placeStyles.removeAll()
    self.prepareStylesAndLayers(on: map)

    if let pending = self.pendingCamera {
      self.moveCamera(to: pending.camera, animated: false)
      self.pendingCamera = nil
    }
    if self.isActive {
      self.controller?.activateEngine()
    } else if self.viewContainer?.superview == nil {
      self.controller?.pauseEngine()
    }
    self.flushPendingContent()
    self.fitOverview(in: map.viewRect.size)
    self.delegate?.mapDisplayDidBecomeReady(self)
  }

  /// 컨테이너 크기가 바뀌면 지도 뷰 영역도 맞춘다.
  ///
  /// - Parameter size: 새 크기.
  func containerDidResized(_ size: CGSize) {
    guard size.width > 0, size.height > 0 else { return }

    self.kakaoMap?.viewRect = CGRect(origin: .zero, size: size)
    self.fitOverview(in: size)
  }

  /// 카카오맵 인증 실패를 화면에 알린다.
  ///
  /// - Parameters:
  ///   - errorCode: 카카오맵 인증 오류 코드.
  ///   - desc: 인증 오류 설명.
  func authenticationFailed(_ errorCode: Int, desc: String) {
    self.fail("카카오맵 인증에 실패했어요. 연결 상태와 앱 등록 정보를 확인해 주세요.")
  }

  /// SDK가 지도 뷰를 생성하지 못한 경우 다시 시도할 수 있게 한다.
  ///
  /// - Parameters:
  ///   - viewName: 생성에 실패한 지도 이름이다.
  ///   - viewInfoName: 요청에 사용한 지도 정보 이름이다.
  func addViewFailed(_ viewName: String, viewInfoName: String) {
    self.fail("지도를 표시하지 못했어요.")
  }

  /// 실패한 엔진만 정리하고 카메라, 마커와 경로 요청은 재시도까지 보관한다.
  ///
  /// - Parameter message: 인증 정보를 제외한 사용자 안내다.
  private func fail(_ message: String) {
    self.timeout?.cancel()
    self.timeout = nil
    self.controller?.delegate = nil
    self.controller?.resetEngine()
    self.controller = nil
    self.kakaoMap = nil
    self.viewContainer?.removeFromSuperview()
    self.viewContainer = nil
    // 길찾기 사전 준비 실패는 화면에 연결할 때 다시 시도한다.
    guard self.host != nil else { return }

    self.delegate?.mapDisplay(self, didFailWith: message)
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
    /// 탭이 들어온 현재 시각이다.
    let now = Date()
    guard
      now.timeIntervalSince(self.lastCameraMoveDate) > Metric.tapAfterCameraMoveInterval,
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
    guard layerID == Identifier.markerLayer else { return }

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
      self.overview = nil
      self.delegate?.mapDisplayWillMoveByUser(self)
    }
  }

  /// 카메라가 멈추면 위치와 출발 화살표를 갱신하고 카메라 상태를 화면에 전달한다.
  ///
  /// - Parameters:
  ///   - kakaoMap: 이벤트가 발생한 카카오맵.
  ///   - by: 카메라 이동의 원인.
  func cameraDidStopped(kakaoMap: KakaoMap, by: MoveBy) {
    self.lastCameraMoveDate = Date()
    if self.isActive, self.kakaoMap === kakaoMap, let route = self.appliedContent.route {
      self.restoreRouteLines(on: kakaoMap)
      self.applyCurrentLocation(self.appliedContent, to: kakaoMap)
      self.updateDepartureArrow(for: route, on: kakaoMap)
    }
    self.delegate?.mapDisplay(self, didStopMovingCameraTo: self.currentCamera(of: kakaoMap))
  }
}
#endif
