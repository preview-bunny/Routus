import Foundation

/// 장소 카테고리를 즐겨찾기와 임시 사진에 쓰는 대표 분류로 연결한다.
nonisolated enum PlaceCategoryGroup: String {
  /// 카페와 커피 전문점을 나타낸다.
  case cafe
  /// 공원이나 산책로를 나타낸다.
  case walk
  /// 전시장과 미술관 및 박물관을 나타낸다.
  case gallery
  /// 책을 판매하는 장소를 나타낸다.
  case book
  /// 공방이나 체험 공간을 나타낸다.
  case workshop
  /// 음식점을 나타낸다.
  case food

  /// 카페·산책·전시 필터의 표시 이름이며 다른 분류는 원래 이름을 유지한다.
  var favoritesFilterName: String? {
    switch self {
    case .cafe: return "카페"
    case .walk: return "산책"
    case .gallery: return "전시"
    case .book, .workshop, .food: return nil
    }
  }

  /// 세부 이름부터 확인해 지도 응답과 기존 저장 항목에 같은 분류를 적용한다.
  ///
  /// - Parameter category: 장소 데이터의 기본 또는 계층형 카테고리 이름이다.
  init?(category: String) {
    /// 카테고리 계층을 세부 분류부터 확인할 수 있게 뒤집은 목록이다.
    let components = category.split(separator: ">").reversed()
    for component in components {
      switch component.trimmingCharacters(in: .whitespacesAndNewlines) {
      case "카페", "카페,디저트", "커피", "커피전문점", "디저트카페", "북카페", "베이커리카페":
        self = .cafe
      case "산책", "산책로", "둘레길", "공원", "도시공원", "자연공원", "수목원", "정원":
        self = .walk
      case "전시", "전시,행사", "전시/행사", "전시회", "전시장", "전시관",
           "갤러리", "미술관", "박물관", "과학관", "문화시설":
        self = .gallery
      case "서점", "책방":
        self = .book
      case "공방", "체험", "체험관":
        self = .workshop
      case "음식점", "식당", "한식", "일식", "중식", "양식", "분식":
        self = .food
      default:
        continue
      }
      return
    }
    return nil
  }
}
