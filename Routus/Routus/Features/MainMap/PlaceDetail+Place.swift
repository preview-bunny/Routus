import Foundation

/// 검색 결과 장소로 장소 상세 모델을 만든다.
extension PlaceDetail {
  /// 지도 검색 결과의 장소를 장소 상세 화면용 모델로 바꾼다.
  init(_ place: Place) {
    /// 장소의 부가 정보를 상세 모델 형식으로 바꾼 값.
    let details = place.details.map {
      Details(
        address: $0.address,
        summary: $0.summary,
        imageURL: $0.imageURL,
        rating: $0.rating,
        reviewCount: $0.reviewCount,
        openingHoursText: $0.openingHoursText,
        priceKRWPerPerson: $0.priceKRWPerPerson
      )
    }
    self.init(
      id: place.id,
      name: place.name,
      category: place.category,
      purpose: nil,
      details: details
    )
  }
}
