import Foundation

/// 장소 거리와 도보 시간을 화면용 문자열로 바꾼다.
nonisolated enum PlaceFormatters {
  /// 1km 미만은 미터, 1km 이상은 킬로미터로 표기한다.
  ///
  /// - Parameter meters: 표시할 거리이며 단위는 미터다.
  /// - Returns: 거리에 맞는 단위를 붙인 문자열이다.
  static func distanceText(meters: Int) -> String {
    guard
      meters >= 1_000
    else {
      return "\(max(meters, 0))m"
    }

    /// 킬로미터 단위 거리다.
    let kilometers = Double(meters) / 1_000
    /// 소수 첫째 자리로 반올림한 거리이며 단위는 킬로미터다.
    let rounded = (kilometers * 10).rounded() / 10
    if rounded == rounded.rounded() {
      return "\(Int(rounded))km"
    }
    return String(format: "%.1fkm", rounded)
  }

  /// 도보 예상 시간을 표시한다.
  ///
  /// - Parameter seconds: 이동 시간(초)이다.
  /// - Returns: 도보 이동 시간 문구다.
  static func walkingDurationText(seconds: Int) -> String {
    self.durationText(seconds: seconds, transport: "도보")
  }

  /// 이동 수단 이름과 함께 예상 시간을 표시한다.
  ///
  /// - Parameters:
  ///   - seconds: 이동 시간(초)이다.
  ///   - transport: 화면에 표시할 이동 수단 이름이다.
  /// - Returns: 시간과 분으로 표현한 예상 시간이다.
  static func durationText(seconds: Int, transport: String) -> String {
    /// 분 단위로 반올림한 소요 시간이다. 최소 1분이다.
    let minutes = max(Int((Double(seconds) / 60).rounded()), 1)
    guard
      minutes >= 60
    else {
      return "\(transport) \(minutes)분"
    }

    /// 소요 시간 중 시간 단위다.
    let hours = minutes / 60
    /// 시간 단위를 뺀 나머지 분이다.
    let rest = minutes % 60
    return rest == 0 ? "\(transport) \(hours)시간" : "\(transport) \(hours)시간 \(rest)분"
  }
}
