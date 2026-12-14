import Foundation

extension PlaceDetail {
  /// 지도 검색 결과의 장소를 장소 상세 화면용 모델로 바꾼다.
  init(_ place: Place) {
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
