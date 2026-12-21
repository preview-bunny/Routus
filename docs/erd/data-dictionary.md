# Routus 데이터 정의서

[전체 구조도](Routus-ERD.png) · [제출용 PDF](Routus-ERD.pdf) · [draw.io 원본](Routus-ERD.drawio)

기준은 `develop`의 `7f2aa87`입니다. 서버의 장소와 행사, 기기 한 대의 즐겨찾기와 활동을 연결하는 **논리적 ERD**입니다.
그림의 이름은 데이터의 역할을 나타냅니다. 실제 저장 위치와 필드명은 아래에 적었습니다.
화면의 일시적인 검색 상태와 지도 인증 정보는 범위에서 제외합니다.

## 관계 읽기

| 출발점 한 건 | 연결 대상 | 개수 | 연결 기준 |
| --- | --- | --- | --- |
| PLACE | EVENT | 0개 이상 | 행사마다 `placeID`로 장소 한 곳을 지정합니다. |
| PLACE | ACTIVITY_OPTION | 0개 이상 | 장소의 `activities` 배열에 활동이 들어 있습니다. |
| PLACE | FAVORITE | 0개 또는 1개 | 기기에서 `placeID`가 고유합니다. |
| ACTIVITY_OPTION | EXECUTION | 0개 또는 1개 | 선택한 활동의 `placeID`와 `activityID`를 보관합니다. 전체 진행 건수도 최대 1개입니다. |
| ACTIVITY_OPTION | ACTIVITY_RECORD | 0개 이상 | 같은 활동을 반복해도 실행마다 다른 `executionID`를 남깁니다. |

실선은 포함 관계, 점선은 식별자로 연결한 관계입니다. **PK**는 논리 식별자, **UK**는 중복을 허용하지 않는 값,
**REF**는 참조, **GEN**은 서버가 만든 값입니다. 저장소 간에 외래 키 제약이나 연쇄 삭제가 적용되지 않습니다.
`?`는 일부 항목에서 빠지거나 값이 없을 수 있음을 뜻합니다. 날짜와 시각은 논리 타입으로 표기합니다.

## 서버 원본과 추천 응답

[장소와 행사 원본](../../backend/data/places.json) · [데이터 검증](../../backend/validate_demo_data.py) · [후보 생성 코드](../../backend/lambda_function.py)

### PLACE · places[]

| 필드 | 타입 | 의미 |
| --- | --- | --- |
| `id` | String | 장소 식별자. 행사와 기기 데이터가 이 값을 참조합니다. |
| `name`, `category`, `areaId` | String | 장소명, 분류, 지역 코드 |
| `latitude`, `longitude` | Double | 위도와 경도(도) |
| `coordinateReference` | String | 좌표를 정한 기준 지점 |
| `indoorOutdoor`, `setting` | String, String? | 실내외 구분과 환경 정보 |
| `isMock` | Bool? | 가상 장소 표시 |
| `details.address`, `details.summary` | String, String? | 주소와 소개. 가상 장소의 주소는 실제와 다를 수 있습니다. |
| `details.rating`, `details.reviewCount` | Double, Int | 시연용 별점과 리뷰 수 |
| `details.priceKRWPerPerson` | Int? | 1인당 필수 비용(원) |
| `details.openingHoursText`, `details.openingHoursByWeekday` | String?, Object? | 영업 안내와 요일별 시간대 |
| `hoursSource`, `sourceURLs`, `searchTags` | String?, [String]?, Object? | 운영 시간 근거, 출처, 검색 태그 |
| `activities` | Array? | 아래 활동 항목의 배열 |

### EVENT · events[]

| 필드 | 타입 | 의미 |
| --- | --- | --- |
| `id`, `placeID` | String | 행사 식별자와 개최 장소의 `PLACE.id` |
| `title`, `category`, `setting` | String | 행사명, 분류, 환경 |
| `startsOn`, `endsOn` | Date | 행사 시작일과 종료일 |
| `dailyHours` | Object | 행사 운영 시간 |
| `admissionKRWPerPerson` | Int? | 1인 입장료(원). 미확인과 무료를 구분합니다. |
| `entryNote`, `ticketNote`, `verifiedTicketThroughOn` | String?, String?, Date? | 입장 안내, 예매 안내, 예매 확인 기한 |
| `sourceURLs`, `isMock` | [String], Bool? | 출처와 가상 행사 표시 |

### ACTIVITY_OPTION · places[].activities[]

| 원본 | 서버 응답 | 변환 |
| --- | --- | --- |
| `type`, `name` | `activityType`, `activityName` | 유형 코드와 이름을 문자열로 전달합니다. |
| `durationMinutes` | `estimatedDurationSeconds` | 현장 활동 시간(정수 분)에 60을 곱해 초로 변환합니다. |
| 상위 장소 ID, 유형, 원본 배열 위치 | `activityID` | `{place.id}:{type}:{index}` 형식의 문자열입니다. 위치는 0부터 시작합니다. |
| 상위 장소의 `details.priceKRWPerPerson` | `estimatedCostKRWPerPerson` | 유효한 금액이 있으면 1인 예상 비용(원)을 포함합니다. |

배열 순서가 바뀌면 같은 활동의 ID도 바뀔 수 있습니다. 진행 상태와 완료 기록은 당시 이름과 유형을 함께 저장합니다.

## 기기 데이터

### FAVORITE · Core Data

[FavoritePlaceRecord 모델](../../Routus/Routus/Features/Favorites/Data/CoreDataFavoritesStore.swift)은 앱의 Application Support 폴더에 있는 `RoutusFavorites.sqlite`에 저장됩니다.

| 필드 | 타입 | 의미 |
| --- | --- | --- |
| `placeID` | String | 장소 참조이자 고유 제약이 적용되는 값 |
| `placeData` | Binary | 저장 당시 장소를 JSON으로 인코딩한 값 |
| `recommendationData` | Binary? | 추천 활동을 함께 저장한 경우의 JSON |
| `updatedAt` | Date | 마지막 저장 시각 |

### EXECUTION과 ACTIVITY_RECORD · Activities.json

[파일 저장소](../../Routus/Routus/Features/Activity/Data/FileActivityStore.swift)는 Application Support의 한 파일에 `active`, `history`, `preferences`를 보관합니다.
[진행 중인 실행](../../Routus/Routus/Features/Activity/Model/ActivityExecution.swift)과 [완료 기록](../../Routus/Routus/Features/Activity/Data/ActivityStore.swift)은 다음 다섯 문자열을 공유합니다.

- `placeID`, `placeName`은 장소 식별자와 이름입니다.
- `activityID`, `activityName`, `activityType`은 선택한 활동의 식별자, 이름, 유형입니다.

| active 필드 | 타입 | 의미 |
| --- | --- | --- |
| `executionID` | UUID | 활동을 결정할 때마다 발급하는 실행 식별자 |
| `destination`, `estimatedCostKRWPerPerson` | Coordinate, Int? | 목적지 좌표와 1인 예상 비용(원) |
| `decidedAt`, `needsReconfirmation` | Date, Bool | 결정 시각과 재확인 필요 여부 |
| `schedule.origin`, `schedule.isEstimated` | Coordinate, Bool | 출발 좌표와 추정 일정 여부 |
| `schedule.departureAt`, `schedule.endAt`, `schedule.deadline` | Date | 출발, 예상 종료, 사용자가 설정한 마감 시각 |
| `schedule.walkingSeconds`, `schedule.activitySeconds` | Int | 편도 도보 시간과 현장 활동 시간(초) |
| `schedule.earliestArrivalAt`, `schedule.latestArrivalAt` | Date?, Date | 도착 가능한 최초·최종 시각 |
| `reminder.requestID`, `reminder.identifier` | UUID, String | 알림 요청과 예약을 구분하는 값 |
| `reminder.mode`, `reminder.fireAt`, `reminder.status` | String, Date?, String? | 알림 방식, 발송 시각, 처리 상태 |

직접 완료할 때 현재 실행 ID와 요청 ID가 일치해야 합니다. 저장소는 `history[]`에 공통 필드와 [completion](../../Routus/Routus/Features/Activity/Model/ActivityCompletion.swift)을 추가하고 `active`를 비웁니다.
취소하면 기록을 만들지 않습니다. 완료된 실행의 일정이나 알림 객체는 기록에 복제하지 않습니다.

| history[].completion 필드 | 타입 | 의미 |
| --- | --- | --- |
| `executionID` | UUID | 완료된 실행의 ID. 기록 삭제와 평가 수정에 사용합니다. |
| `completedAt` | Date | 서울 시간 기준 집계 월을 정하는 완료 시각 |
| `actualMinutes` | Int | 도보를 제외한 실제 활동 시간(분) |
| `actualCostKRW` | Int? | 실제 지출(원). 0은 무료, 값이 없으면 미입력입니다. |
| `rating` | Enum | `good` 또는 `normal`. 장소 별점과 별개인 개인 평가입니다. |

[월간 요약](../../Routus/Routus/Features/Activity/Model/MonthlySummary.swift)은 완료 내역에서 계산합니다.

### 기기별 설정

- [취향 설정](../../Routus/Routus/Features/Activity/Model/ActivityPreferences.swift)은 `preferences.enabled`(Bool, 기본 꺼짐), `clearedAt`(Date?), `dismissals`(배열)를 보관합니다. 관심 없음 항목은 `placeID`, `activityID`, `type`(String)과 `date`(Date)를 담습니다.
- [화면 설정](../../Routus/Routus/Features/MyPage/Model/MyPagePreferences.swift)은 UserDefaults의 `appearance.theme`, `appearance.language`, `appearance.textSize`에 각각 문자열로 저장합니다.
