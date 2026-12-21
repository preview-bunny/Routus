import Foundation

/// 대중교통 경로 비교와 상세에서 공유할 문구를 구성한다.
extension TransitDetails {
  /// 각 탑승 구간의 대표 노선을 환승 순서대로 표시한다.
  var lines: String {
    self.steps.filter { $0.kind != .walking }.map { $0.line }.joined(separator: " → ")
  }

  /// 환승 횟수와 단일 요금 또는 요금 범위다.
  var costSummary: String {
    /// 환승하지 않으면 직행으로 표시한다.
    let change = self.transfers == 0 ? "환승 없음" : "환승 \(self.transfers)회"
    guard
      let fare = self.fare
    else {
      return change + " · 요금 정보 없음"
    }

    /// 구간에 따라 요금이 달라질 때만 상한도 표시한다.
    let price = fare.lowerBound == fare.upperBound
      ? "\(fare.lowerBound.formatted())원"
      : "\(fare.lowerBound.formatted())~\(fare.upperBound.formatted())원"

    return change + " · " + price
  }
}

/// 대중교통 상세의 이동 수단과 승하차 정보를 구성한다.
extension TransitDetails.Step {
  /// 이용 가능한 대표 노선이나 수단 이름이다.
  var line: String {
    switch self.kind {
    case .walking: return "도보"
    case .bus: return self.vehicles.first.map { "버스 " + $0 } ?? "버스"
    case .subway: return self.vehicles.first ?? "지하철"
    }
  }

  /// 구간별 소요 시간과 거리를 표시한다.
  var title: String {
    /// 시간이 없는 구간에서는 임의로 1분을 붙이지 않는다.
    let time = self.time > 0
      ? PlaceFormatters.durationText(seconds: self.time, transport: self.line) : self.line

    return time + " · " + PlaceFormatters.distanceText(meters: self.distance)
  }

  /// 노선의 승하차 정류장과 대체 노선 또는 도보 환승 문구다.
  var descriptionText: String {
    guard
      self.kind != .walking,
      self.stops.count >= 2,
      let first = self.stops.first,
      let last = self.stops.last
    else {
      return self.guidance
    }

    /// 첫 정류장부터 마지막 정류장까지 이동하는 구간이다.
    let ride = "\(first) 승차 → \(last) 하차"
    guard
      self.vehicles.count > 1
    else {
      return ride
    }

    return ride + "\n다른 노선 · " + self.vehicles.dropFirst().joined(separator: ", ")
  }

  /// 구간을 구분하는 시스템 아이콘 이름이다.
  var symbol: String {
    switch self.kind {
    case .walking: return "figure.walk"
    case .bus: return "bus.fill"
    case .subway: return "tram.fill"
    }
  }
}

/// 환승 도보를 제외한 탑승 수단으로 대중교통 목록을 분류한다.
enum TransitCategory: Int, CaseIterable {
  /// 버스만 이용하는 경로다.
  case bus
  /// 지하철만 이용하는 경로다.
  case subway
  /// 버스와 지하철을 모두 이용하는 경로다.
  case mixed

  /// 목록에 표시할 수단 이름이다.
  var title: String {
    switch self {
    case .bus: return "버스"
    case .subway: return "지하철"
    case .mixed: return "버스+지하철"
    }
  }

  /// 탭을 전환해도 원래 응답의 순번을 유지한다.
  ///
  /// - Parameter routes: 전체 추천 후보 목록이다.
  /// - Returns: 선택한 수단에 해당하는 원본 순번이다.
  func indices(in routes: [WalkingRoute]) -> [Int] {
    routes.indices.filter { routes[$0].transit?.category == self }
  }
}

/// 대중교통 경로에서 실제로 탑승하는 이동 수단을 구한다.
extension TransitDetails {
  /// 같은 수단끼리 환승한 경우 단일 수단 탭에 포함한다.
  var category: TransitCategory {
    if !self.steps.contains(where: { $0.kind == .bus }) {
      return .subway
    }
    return self.steps.contains(where: { $0.kind == .subway }) ? .mixed : .bus
  }
}
