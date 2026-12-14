import Foundation

/// 장소 거리와 도보 시간을 화면용 문자열로 바꾼다.
nonisolated enum PlaceFormatters {
  /// 1km 미만은 미터, 이상은 킬로미터로 표기한다. 예: `300m`, `1.2km`
  static func distanceText(meters: Int) -> String {
    guard meters >= 1_000 else {
      return "\(max(meters, 0))m"
    }
    /// 킬로미터 단위 거리.
    let kilometers = Double(meters) / 1_000
    /// 소수 첫째 자리로 반올림한 거리(킬로미터).
    let rounded = (kilometers * 10).rounded() / 10
    if rounded == rounded.rounded() {
      return "\(Int(rounded))km"
    }
    return String(format: "%.1fkm", rounded)
  }

  /// 도보 예상 시간 표기. 예: `도보 12분`, `도보 1시간 5분`
  static func walkingDurationText(seconds: Int) -> String {
    /// 분 단위로 올림한 소요 시간. 최소 1분이다.
    let minutes = max(Int((Double(seconds) / 60).rounded()), 1)
    guard minutes >= 60 else {
      return "도보 \(minutes)분"
    }
    /// 소요 시간 중 시간 단위.
    let hours = minutes / 60
    /// 시간 단위를 뺀 나머지 분.
    let rest = minutes % 60
    return rest == 0 ? "도보 \(hours)시간" : "도보 \(hours)시간 \(rest)분"
  }
}
