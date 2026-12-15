import Foundation

/// 검색 결과와 샘플을 장소 상세 화면에 표시하기 위한 모델입니다.
struct PlaceDetail: Decodable {
  /// 장소의 기본 이미지를 선택하는 방문 목적입니다.
  enum Purpose: String, Decodable {
    /// 휴식을 위한 방문입니다.
    case rest
    /// 데이트를 위한 방문입니다.
    case date
    /// 혼자 시간을 보내기 위한 방문입니다.
    case soloTime
    /// 문화 행사나 전시 관람을 위한 방문입니다.
    case cultureExhibition
    /// 운동이나 산책을 위한 방문입니다.
    case exerciseWalk
    /// 음식을 즐기기 위한 방문입니다.
    case foodTour

    /// 방문 목적에 맞는 기본 이미지의 에셋 이름입니다.
    var imageAssetName: String {
      switch self {
      case .rest:
        return "PlaceDetailRest"
      case .date:
        return "PlaceDetailDate"
      case .soloTime:
        return "PlaceDetailSoloTime"
      case .cultureExhibition:
        return "PlaceDetailCultureExhibition"
      case .exerciseWalk:
        return "PlaceDetailExerciseWalk"
      case .foodTour:
        return "PlaceDetailFoodTour"
      }
    }
  }

  /// 검색 결과와 샘플에서 함께 사용하는 상세 정보입니다.
  typealias Details = PlaceDetails

  /// 검색과 즐겨찾기에서 같은 장소를 구분하는 식별자입니다.
  let id: String
  /// 상세 화면과 지도에 표시할 장소 이름입니다.
  let name: String
  /// 카페나 전시 등 장소의 분류입니다.
  let category: String
  /// 대표 사진이 없을 때 기본 이미지 선택에 쓰는 방문 목적입니다.
  let purpose: Purpose?
  /// 주소와 영업시간 등 제공된 상세 정보입니다.
  let details: Details?

  /// 장소 또는 지도 중심의 위도이며 단위는 도입니다.
  var latitude: Double? = nil
  /// 장소 또는 지도 중심의 경도이며 단위는 도입니다.
  var longitude: Double? = nil
  /// 좌표가 장소 대신 행정 구역의 중심을 나타내는지 표시합니다.
  var isApproximateLocation: Bool? = nil
}

/// 성수 일대를 배경으로 만든 가상 장소입니다.
///
/// 상세 정보가 비어 있는 경우도 포함합니다.
let samplePlaces: [PlaceDetail] = [
  PlaceDetail(
    id: "sample-place-01",
    name: "유리온실 카페",
    category: "카페",
    purpose: .rest,
    details: .init(
      address: "서울 강남구 강남대로110길 51",
      summary: "햇빛 드는 창가에서 커피와 파운드케이크를 즐겨요.",
      imageURL: nil,
      rating: 4.7,
      reviewCount: 132,
      openingHoursText: "매일 10:00–21:00",
      priceKRWPerPerson: 8500
    )
  ),
  PlaceDetail(
    id: "sample-place-02",
    name: "모서리 로스터스",
    category: "카페",
    purpose: .rest,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "원두를 골라 드립 커피를 마실 수 있어요.",
      imageURL: nil,
      rating: 4.5,
      reviewCount: 86,
      openingHoursText: "화–일 11:00–20:00",
      priceKRWPerPerson: 6500
    )
  ),
  PlaceDetail(
    id: "sample-place-03",
    name: "오후의 밀방",
    category: "베이커리",
    purpose: .foodTour,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "오후에 구운 소금빵과 계절 과일 타르트를 판매해요.",
      imageURL: nil,
      rating: 4.6,
      reviewCount: 114,
      openingHoursText: "매일 09:00–19:00",
      priceKRWPerPerson: 9000
    )
  ),
  PlaceDetail(
    id: "sample-place-04",
    name: "잔잔한 찻상",
    category: "찻집",
    purpose: .rest,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "차분한 공간에서 잎차와 작은 한과를 곁들일 수 있어요.",
      imageURL: nil,
      rating: 4.4,
      reviewCount: 59,
      openingHoursText: "수–일 12:00–20:00",
      priceKRWPerPerson: 12000
    )
  ),
  PlaceDetail(
    id: "sample-place-05",
    name: "연필숲 책방",
    category: "독립서점",
    purpose: .soloTime,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "독립 출판물과 산문집을 다루는 작은 서점이에요.",
      imageURL: nil,
      rating: 4.8,
      reviewCount: 47,
      openingHoursText: "화–일 12:00–19:00",
      priceKRWPerPerson: nil
    )
  ),
  PlaceDetail(
    id: "sample-place-06",
    name: "한 페이지 라운지",
    category: "북카페",
    purpose: .soloTime,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "혼자 책을 읽기 좋은 자리와 작은 책장이 있어요.",
      imageURL: nil,
      rating: 4.5,
      reviewCount: 68,
      openingHoursText: "매일 11:00–22:00",
      priceKRWPerPerson: 9500
    )
  ),
  PlaceDetail(
    id: "sample-place-07",
    name: "느린결 갤러리",
    category: "전시",
    purpose: .cultureExhibition,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "사진과 드로잉 중심의 소규모 기획전을 열어요.",
      imageURL: nil,
      rating: 4.6,
      reviewCount: 73,
      openingHoursText: "화–일 11:00–18:00",
      priceKRWPerPerson: 0
    )
  ),
  PlaceDetail(
    id: "sample-place-08",
    name: "프레임 뒤편",
    category: "전시",
    purpose: .cultureExhibition,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "독립 작가의 포스터와 소형 인쇄물을 감상할 수 있어요.",
      imageURL: nil,
      rating: 4.3,
      reviewCount: 31,
      openingHoursText: "목–일 13:00–19:00",
      priceKRWPerPerson: 5000
    )
  ),
  PlaceDetail(
    id: "sample-place-09",
    name: "작은 사계 전시실",
    category: "전시",
    purpose: .cultureExhibition,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "계절을 주제로 한 공예품과 일러스트를 모아 전시해요.",
      imageURL: nil,
      rating: 4.7,
      reviewCount: 54,
      openingHoursText: "수–일 12:00–19:00",
      priceKRWPerPerson: 7000
    )
  ),
  PlaceDetail(
    id: "sample-place-10",
    name: "흙빛 공방",
    category: "공방",
    purpose: .date,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "손으로 빚어 작은 접시나 컵을 만드는 체험을 제공해요.",
      imageURL: nil,
      rating: 4.8,
      reviewCount: 91,
      openingHoursText: "화–일 11:00–20:00",
      priceKRWPerPerson: 35000
    )
  ),
  PlaceDetail(
    id: "sample-place-11",
    name: "손끝 노트 스튜디오",
    category: "공방",
    purpose: .soloTime,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "종이와 표지를 골라 나만의 노트를 만드는 작업실이에요.",
      imageURL: nil,
      rating: 4.6,
      reviewCount: 28,
      openingHoursText: "목–일 12:00–18:00",
      priceKRWPerPerson: 22000
    )
  ),
  PlaceDetail(
    id: "sample-place-12",
    name: "향기 서랍",
    category: "공방",
    purpose: .date,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "여러 향을 맡아 보고 취향에 맞게 조합할 수 있어요.",
      imageURL: nil,
      rating: 4.7,
      reviewCount: 62,
      openingHoursText: "매일 12:00–20:00",
      priceKRWPerPerson: 29000
    )
  ),
  PlaceDetail(
    id: "sample-place-13",
    name: "따뜻한 한 그릇",
    category: "한식",
    purpose: .foodTour,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "계절 재료를 올린 덮밥과 따뜻한 국을 내는 작은 식당이에요.",
      imageURL: nil,
      rating: 4.4,
      reviewCount: 145,
      openingHoursText: "월–토 11:30–21:00",
      priceKRWPerPerson: 13000
    )
  ),
  PlaceDetail(
    id: "sample-place-14",
    name: "청록 면식당",
    category: "면요리",
    purpose: .foodTour,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "담백한 국수와 매콤한 비빔면을 선택할 수 있어요.",
      imageURL: nil,
      rating: 4.5,
      reviewCount: 118,
      openingHoursText: "화–일 11:30–20:30",
      priceKRWPerPerson: 11000
    )
  ),
  PlaceDetail(
    id: "sample-place-15",
    name: "가벼운 접시",
    category: "브런치",
    purpose: .date,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "토스트와 구운 채소, 수프를 간단한 한 끼로 즐길 수 있어요.",
      imageURL: nil,
      rating: 4.6,
      reviewCount: 103,
      openingHoursText: "매일 10:00–18:00",
      priceKRWPerPerson: 16500
    )
  ),
  PlaceDetail(
    id: "sample-place-16",
    name: "두 번째 숟가락",
    category: "양식",
    purpose: .foodTour,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "작은 접시 요리와 파스타를 한 자리에서 맛볼 수 있어요.",
      imageURL: nil,
      rating: 4.5,
      reviewCount: 96,
      openingHoursText: "화–일 12:00–21:30",
      priceKRWPerPerson: 19000
    )
  ),
  PlaceDetail(
    id: "sample-place-17",
    name: "새벽콩 식탁",
    category: "채식",
    purpose: .foodTour,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "콩과 제철 채소를 사용한 식물성 메뉴를 제공해요.",
      imageURL: nil,
      rating: 4.7,
      reviewCount: 77,
      openingHoursText: "수–일 11:30–20:00",
      priceKRWPerPerson: 15000
    )
  ),
  PlaceDetail(
    id: "sample-place-18",
    name: "한입 정류장",
    category: "간식",
    purpose: .foodTour,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "포장하기 좋은 작은 구움과자와 차가운 음료를 판매해요.",
      imageURL: nil,
      rating: 4.2,
      reviewCount: 43,
      openingHoursText: "월–토 11:00–20:00",
      priceKRWPerPerson: 5500
    )
  ),
  PlaceDetail(
    id: "sample-place-19",
    name: "달빛 젤라토",
    category: "디저트",
    purpose: .date,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "계절 과일을 사용한 젤라토와 우유 맛 젤라토가 있어요.",
      imageURL: nil,
      rating: 4.6,
      reviewCount: 83,
      openingHoursText: "화–일 12:00–21:00",
      priceKRWPerPerson: 6000
    )
  ),
  PlaceDetail(
    id: "sample-place-20",
    name: "초록 포켓정원",
    category: "공원",
    purpose: .exerciseWalk,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "작은 화단과 벤치가 있어 잠시 앉아 쉬기 좋아요.",
      imageURL: nil,
      rating: 4.4,
      reviewCount: 35,
      openingHoursText: "상시 개방",
      priceKRWPerPerson: 0
    )
  ),
  PlaceDetail(
    id: "sample-place-21",
    name: "바람길 쉼터",
    category: "산책",
    purpose: .exerciseWalk,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "나무 그늘을 따라 걷다가 벤치에서 쉴 수 있어요.",
      imageURL: nil,
      rating: 4.3,
      reviewCount: 26,
      openingHoursText: "상시 개방",
      priceKRWPerPerson: 0
    )
  ),
  PlaceDetail(
    id: "sample-place-22",
    name: "느린 걸음 마당",
    category: "산책",
    purpose: .exerciseWalk,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "보행로와 작은 정원이 이어지는 짧은 산책 공간이에요.",
      imageURL: nil,
      rating: nil,
      reviewCount: nil,
      openingHoursText: "상시 개방",
      priceKRWPerPerson: 0
    )
  ),
  PlaceDetail(
    id: "sample-place-23",
    name: "리듬 한 칸",
    category: "음악 감상",
    purpose: .soloTime,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "헤드폰으로 여러 음반을 들어 볼 수 있어요.",
      imageURL: nil,
      rating: 4.5,
      reviewCount: 39,
      openingHoursText: "수–일 13:00–21:00",
      priceKRWPerPerson: 10000
    )
  ),
  PlaceDetail(
    id: "sample-place-24",
    name: "오후 상영실",
    category: "영화",
    purpose: .cultureExhibition,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "독립 단편을 중심으로 소규모 상영을 진행해요.",
      imageURL: nil,
      rating: 4.7,
      reviewCount: 52,
      openingHoursText: nil,
      priceKRWPerPerson: 12000
    )
  ),
  PlaceDetail(
    id: "sample-place-25",
    name: "나무 큐브 보드룸",
    category: "보드게임",
    purpose: .date,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "처음 온 손님에게 짧은 게임을 안내해 줘요.",
      imageURL: nil,
      rating: 4.4,
      reviewCount: 64,
      openingHoursText: "매일 13:00–22:00",
      priceKRWPerPerson: 8000
    )
  ),
  PlaceDetail(
    id: "sample-place-26",
    name: "필름 모퉁이",
    category: "사진",
    purpose: .date,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "셀프 촬영과 작은 인화 체험을 할 수 있는 공간이에요.",
      imageURL: nil,
      rating: 4.5,
      reviewCount: 46,
      openingHoursText: "화–일 12:00–20:00",
      priceKRWPerPerson: 18000
    )
  ),
  PlaceDetail(
    id: "sample-place-27",
    name: "사각사각 소품점",
    category: "소품점",
    purpose: .soloTime,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "엽서와 메모지, 손으로 만든 작은 소품을 둘러볼 수 있어요.",
      imageURL: nil,
      rating: 4.3,
      reviewCount: 33,
      openingHoursText: "수–일 12:00–19:00",
      priceKRWPerPerson: nil
    )
  ),
  PlaceDetail(
    id: "sample-place-28",
    name: "잎새 교환소",
    category: "식물 가게",
    purpose: .rest,
    details: .init(
      address: "서울 성동구 성수동1가",
      summary: "작은 화분을 구경하고 기르는 법을 배울 수 있어요.",
      imageURL: nil,
      rating: nil,
      reviewCount: nil,
      openingHoursText: "목–일 12:00–18:00",
      priceKRWPerPerson: nil
    )
  ),
  PlaceDetail(
    id: "sample-place-29",
    name: "깜짝 종이상점",
    category: "팝업",
    purpose: .cultureExhibition,
    details: .init(
      address: "서울 성동구 성수동2가",
      summary: "기간에 따라 주제가 바뀌는 작은 종이 공예 전시 공간이에요.",
      imageURL: nil,
      rating: nil,
      reviewCount: nil,
      openingHoursText: nil,
      priceKRWPerPerson: 0
    )
  ),
  PlaceDetail(
    id: "sample-place-30",
    name: "골목 작은 전시대",
    category: "전시",
    purpose: .cultureExhibition,
    details: .init(
      address: nil,
      summary: "골목에서 소형 일러스트를 둘러볼 수 있어요.",
      imageURL: nil,
      rating: nil,
      reviewCount: nil,
      openingHoursText: nil,
      priceKRWPerPerson: nil
    )
  )
]
