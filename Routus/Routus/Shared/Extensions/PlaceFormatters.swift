import Foundation

nonisolated enum PlaceFormatters {
  /// 1km 미만은 미터, 이상은 킬로미터로 표기한다. 예: `300m`, `1.2km`
  static func distanceText(meters: Int) -> String {
    guard meters >= 1_000 else {
      return "\(max(meters, 0))m"
    }
    let kilometers = Double(meters) / 1_000
    let rounded = (kilometers * 10).rounded() / 10
    if rounded == rounded.rounded() {
      return "\(Int(rounded))km"
    }
    return String(format: "%.1fkm", rounded)
  }

  /// 도보 예상 시간 표기. 예: `도보 12분`, `도보 1시간 5분`
  static func walkingDurationText(seconds: Int) -> String {
    let minutes = max(Int((Double(seconds) / 60).rounded()), 1)
    guard minutes >= 60 else {
      return "도보 \(minutes)분"
    }
    let hours = minutes / 60
    let rest = minutes % 60
    return rest == 0 ? "도보 \(hours)시간" : "도보 \(hours)시간 \(rest)분"
  }
}
