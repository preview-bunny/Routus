import Foundation

/// 실시간 안내와 상세 목록에서 같은 방향 아이콘을 사용한다.
extension WalkingInstruction.Direction {
  /// 이동 수단에 관계없이 출발지에 표시하는 시스템 이미지 이름이다.
  static let departureSymbolName = "location.circle.fill"

  /// 이동 방향을 나타내는 시스템 이미지 이름이다.
  var symbolName: String {
    switch self {
    case .left: return "arrow.turn.up.left"
    case .right: return "arrow.turn.up.right"
    case .reverse: return "arrow.uturn.down"
    case .straight: return "arrow.up"
    case .destination: return "flag.checkered"
    }
  }
}

/// 자동차 경로 상세에서 주소가 있는 출발 행과 중복되는 안내를 제외한다.
extension DrivingDetails {
  /// 첫 안내가 출발지일 때만 해당 행을 제외하고 목적지와 구간 안내를 유지한다.
  var displayGuides: [Guide] {
    guard
      self.guides.first?.guidance.trimmingCharacters(in: .whitespacesAndNewlines)
        == "출발지"
    else {
      return self.guides
    }

    return Array(self.guides.dropFirst())
  }
}

/// 자동차 안내에도 도보와 자전거에서 사용하는 출발·회전·도착 아이콘을 적용한다.
extension DrivingDetails.Guide {
  /// 안내 문구에서 확인한 동작을 표시하고 방향이 불분명하면 자동차를 표시한다.
  var symbolName: String {
    /// 지명과 거리 설명을 포함할 수 있는 자동차 안내 문구다.
    let text = self.guidance.trimmingCharacters(in: .whitespacesAndNewlines)
    if let direction = WalkingInstruction.Direction(guidance: text) {
      return direction.symbolName
    }
    switch text {
    case "출발", "출발지":
      return WalkingInstruction.Direction.departureSymbolName
    case "도착", "도착지", "목적지", "목적지 도착":
      return WalkingInstruction.Direction.destination.symbolName
    case "오른쪽 1시 방향", "오른쪽 2시 방향":
      return "arrow.up.right"
    case "왼쪽 10시 방향", "왼쪽 11시 방향":
      return "arrow.up.left"
    default:
      return "car.fill"
    }
  }
}
