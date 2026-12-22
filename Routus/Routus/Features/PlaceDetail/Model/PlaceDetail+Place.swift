import Foundation

/// 검색 결과 장소로 장소 상세 모델을 만든다.
extension PlaceDetail {
  /// 지도 검색 결과의 장소를 장소 상세 화면용 모델로 바꾼다.
  ///
  /// - Parameter place: 검색 결과에서 선택한 장소다.
  init(_ place: Place) {
    /// 장소의 부가 정보를 상세 모델 형식으로 바꾼 값이다.
    let details = place.details.map { info in
      Details(
        address: info.address,
        summary: info.summary,
        imageURL: info.imageURL,
        rating: info.rating,
        reviewCount: info.reviewCount,
        openingHoursText: info.openingHoursText,
        priceKRWPerPerson: info.priceKRWPerPerson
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
