import Foundation

/// 상세 화면에서 선택한 장소의 공개 정보만 공유 문구로 구성한다.
struct PlaceShareContent {
  /// 사용자가 선택한 장소의 이름이다.
  let name: String
  /// 장소에 등록된 주소이며 없으면 생략한다.
  let address: String?
  /// 행정 구역 중심을 제외한 장소의 위치다.
  let coordinate: Coordinate?

  /// 공유 대상 앱이 텍스트만 받아도 장소와 지도 링크를 함께 전달한다.
  var text: String {
    /// 장소명 다음에 확인된 주소와 지도 링크를 차례로 담는다.
    var lines = [self.name]
    if let address = self.address?.trimmingCharacters(in: .whitespacesAndNewlines),
      !address.isEmpty, address != "정보 없음", address != "주소 정보 없음" {
      lines.append(address)
    }

    if let point = self.coordinate,
      (-90...90).contains(point.latitude), (-180...180).contains(point.longitude) {
      lines.append("https://map.kakao.com/link/map/\(point.latitude),\(point.longitude)")
    }
    return lines.joined(separator: "\n")
  }
}
