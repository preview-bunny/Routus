<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Routus/Routus/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-dark-charcoal-1024@1x.png">
  <img src="Routus/Routus/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-light-cream-1024@1x.png" width="88" alt="Routus 앱 아이콘">
</picture>

# Routus

**남은 시간과 1인 예산에 맞춰 지금 할 수 있는 활동을 찾는 iPhone 앱입니다.**

약속까지 30분, 쓸 수 있는 돈은 5천 원이라면 어디까지 다녀올 수 있을까요?
Routus는 목적지까지 **걸어가는 시간과 현장에서 보낼 시간**을 함께 계산합니다.
지도에서 후보를 비교하고, 활동을 결정하고, 끝난 뒤 실제로 쓴 시간과 비용을 기록할 수 있습니다.
추천 시간에는 돌아오는 길이 포함되지 않습니다.

**처음 실행하는 평가자라면** 팀에서 개발용 지도 토큰을 별도로 전달받고
[시작하기](#시작하기)를 따라 주세요. 로그인은 필요 없습니다.
이미 지도가 보인다면 [성수에서 첫 추천 받기](#성수에서-첫-추천-받기)부터 시작하세요.

[주요 화면](#주요-화면) · [시작하기](#시작하기) · [기능 평가 가이드](#기능-평가-가이드) · [기술과 구현](#기술과-구현) · [테스트와 검증](#테스트와-검증) · [팀과 프로젝트 관리](#팀과-프로젝트-관리)

## 주요 화면

성수역에서 다음 약속까지 30분이 남았다면 **AI 추천**으로 갈 만한 곳을 찾아보세요.
장소를 선택하면 편도 도보 시간과 현장 활동 시간, 예상 비용을 함께 확인할 수 있습니다.

| 메인 지도 | 추천 조건 | 추천 결과 | 장소와 예상 비용 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/light/map.jpg" width="200" alt="라이트 모드에서 본 메인 지도"> | <img src="docs/screenshots/light/conditions.jpg" width="200" alt="라이트 모드에서 본 추천 조건"> | <img src="docs/screenshots/light/recommendations.jpg" width="200" alt="라이트 모드에서 본 추천 결과"> | <img src="docs/screenshots/light/detail.jpg" width="200" alt="라이트 모드에서 본 장소와 예상 비용"> |

**이 활동으로 결정하기**를 누르면 종료 알림을 설정할 수 있습니다.
활동을 마친 뒤에는 실제로 쓴 시간과 비용, 평가를 기록합니다.

| 도보 길찾기 | 종료 알림 설정 | 시간·평가·지출 | 내 활동 기록 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/light/directions.jpg" width="200" alt="라이트 모드에서 본 도보 길찾기"> | <img src="docs/screenshots/light/reminder.jpg" width="200" alt="라이트 모드에서 본 종료 알림 설정"> | <img src="docs/screenshots/light/review.jpg" width="200" alt="라이트 모드에서 본 시간·평가·지출"> | <img src="docs/screenshots/light/history.jpg" width="200" alt="라이트 모드에서 본 내 활동 기록"> |

<details>
<summary>추천 대기, 활동 관리, 알림, 월간 요약과 즐겨찾기 보기</summary>

| 추천 대기 | 진행 중인 활동 | 활동 관리 | 종료 알림 수신 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/light/waiting.jpg" width="200" alt="라이트 모드에서 본 추천 대기"> | <img src="docs/screenshots/light/active.jpg" width="200" alt="라이트 모드에서 본 진행 중인 활동"> | <img src="docs/screenshots/light/activity-menu.jpg" width="200" alt="라이트 모드에서 본 활동 관리"> | <img src="docs/screenshots/light/notification.jpg" width="200" alt="라이트 모드에서 본 종료 알림 수신"> |

| 종료 5분 전 | 알림 시각 지정 | 완료 입력 화면 | 월간 요약 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/light/five-minutes.jpg" width="200" alt="라이트 모드에서 본 종료 5분 전"> | <img src="docs/screenshots/light/custom-time.jpg" width="200" alt="라이트 모드에서 본 알림 시각 지정"> | <img src="docs/screenshots/light/completion.jpg" width="200" alt="라이트 모드에서 본 완료 입력 화면"> | <img src="docs/screenshots/light/monthly.jpg" width="200" alt="라이트 모드에서 본 월간 요약"> |

| 즐겨찾기 | 즐겨찾기 편집 | 저장 전 빈 목록 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/light/favorites.jpg" width="200" alt="라이트 모드에서 본 즐겨찾기"> | <img src="docs/screenshots/light/edit-favorites.jpg" width="200" alt="라이트 모드에서 본 즐겨찾기 편집"> | <img src="docs/screenshots/light/empty-favorites.jpg" width="200" alt="라이트 모드에서 본 저장 전 빈 목록"> |

</details>

<details>
<summary>다크 모드 전체 화면 보기</summary>

| 메인 지도 | 추천 조건 | 추천 결과 | 장소와 예상 비용 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/dark/map.jpg" width="200" alt="다크 모드에서 본 메인 지도"> | <img src="docs/screenshots/dark/conditions.jpg" width="200" alt="다크 모드에서 본 추천 조건"> | <img src="docs/screenshots/dark/recommendations.jpg" width="200" alt="다크 모드에서 본 추천 결과"> | <img src="docs/screenshots/dark/detail.jpg" width="200" alt="다크 모드에서 본 장소와 예상 비용"> |

| 도보 길찾기 | 종료 알림 설정 | 시간·평가·지출 | 내 활동 기록 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/dark/directions.jpg" width="200" alt="다크 모드에서 본 도보 길찾기"> | <img src="docs/screenshots/dark/reminder.jpg" width="200" alt="다크 모드에서 본 종료 알림 설정"> | <img src="docs/screenshots/dark/review.jpg" width="200" alt="다크 모드에서 본 시간·평가·지출"> | <img src="docs/screenshots/dark/history.jpg" width="200" alt="다크 모드에서 본 내 활동 기록"> |

| 추천 대기 | 진행 중인 활동 | 활동 관리 | 종료 알림 수신 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/dark/waiting.jpg" width="200" alt="다크 모드에서 본 추천 대기"> | <img src="docs/screenshots/dark/active.jpg" width="200" alt="다크 모드에서 본 진행 중인 활동"> | <img src="docs/screenshots/dark/activity-menu.jpg" width="200" alt="다크 모드에서 본 활동 관리"> | <img src="docs/screenshots/dark/notification.jpg" width="200" alt="다크 모드에서 본 종료 알림 수신"> |

| 종료 5분 전 | 알림 시각 지정 | 완료 입력 화면 | 월간 요약 |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/dark/five-minutes.jpg" width="200" alt="다크 모드에서 본 종료 5분 전"> | <img src="docs/screenshots/dark/custom-time.jpg" width="200" alt="다크 모드에서 본 알림 시각 지정"> | <img src="docs/screenshots/dark/completion.jpg" width="200" alt="다크 모드에서 본 완료 입력 화면"> | <img src="docs/screenshots/dark/monthly.jpg" width="200" alt="다크 모드에서 본 월간 요약"> |

| 즐겨찾기 | 즐겨찾기 편집 | 저장 전 빈 목록 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/dark/favorites.jpg" width="200" alt="다크 모드에서 본 즐겨찾기"> | <img src="docs/screenshots/dark/edit-favorites.jpg" width="200" alt="다크 모드에서 본 즐겨찾기 편집"> | <img src="docs/screenshots/dark/empty-favorites.jpg" width="200" alt="다크 모드에서 본 저장 전 빈 목록"> |

</details>

## 시작하기

### 실행 환경

| 항목 | 준비 사항 |
| --- | --- |
| 개발 환경 | macOS와 Xcode. 이 문서에서 설정을 확인한 버전은 Xcode 27.2입니다. |
| 실행 기기 | iOS 26.0 이상 iPhone 시뮬레이터 또는 실기기. 세로 화면을 사용합니다. |
| 프로젝트 | Swift 5 언어 모드, UIKit, Storyboard, Swift Package Manager |
| 네트워크 | 최초 패키지 다운로드, 지도 인증, 장소 검색과 추천, 경로 조회에 인터넷 연결이 필요합니다. |
| 인증 | 새 기기에서 처음 지도를 열 때 유효한 개발용 토큰이 필요합니다. |

### 프로젝트 열기

저장소에 접근할 수 있는 계정으로 아래 명령을 실행합니다. 이미 복제했다면 최신 `develop`에서 프로젝트를 엽니다.

```bash
git clone --branch develop https://github.com/preview-bunny/Routus.git
cd Routus
open Routus/Routus.xcodeproj
```

1. Xcode가 Swift Package Manager로 카카오맵 SDK를 내려받을 때까지 기다립니다.
2. 상단에서 `Routus-Demo` 스킴과 iPhone 시뮬레이터를 선택합니다. 이 스킴은 실행할 때 성수역 모의 위치를 자동으로 적용합니다.
3. 처음 사용하는 기기라면 아래 지도 인증을 먼저 진행합니다. 팀의 개발 서버를 사용하는 경우 AWS를 직접 배포할 필요가 없습니다.

### 지도 인증 설정

1. 팀 담당자에게 개발용 토큰을 개별적으로 전달받습니다. 카카오 앱 키를 직접 입력하는 칸이 아닙니다.
2. Xcode의 **Product → Scheme → Manage Schemes…**에서 `Routus-Demo`를 복제합니다. 복제본 이름을 `Routus-Demo-Local`로 지정하고 **Shared**를 해제한 뒤 이 개인 스킴을 선택합니다.
3. **Product → Scheme → Edit Scheme… → Run → Arguments**를 엽니다.
4. **Environment Variables**에서 `+`를 누르고 이름에 `ROUTUS_MAP_DEV_TOKEN`, 값에 전달받은 토큰을 입력합니다. 왼쪽 체크박스를 켭니다.

   자세한 설정 방법은 [Xcode 스킴 환경 변수 설정 안내(Notion)](https://app.notion.com/p/oreumi/2-_-431ebaa8982b8042a44ee59930f249f4?p=e9eebaa8982b83a0b1a28141d5fbe5e4&pm=c)를 참고하세요.

최초 인증에 성공하면 앱은 토큰과 지도 설정을 기기의 보안 저장소인 Keychain에 저장합니다.
이후 환경 변수가 없으면 저장된 토큰을 사용합니다. 값이 비어 있거나 잘못된 변수를 활성화하면 저장값보다 우선하므로 주의하세요.

**토큰을 입력한 스킴 파일이나 설정 화면 캡처를 Git, 이슈, PR에 올리지 마세요.**
[지도 인증과 개인 스킴 안내](docs/specs/ios-map-configuration.md)

### 시뮬레이터에서 성수역 데모 실행

1. 최초 인증은 토큰을 설정한 `Routus-Demo-Local`로 진행합니다. 같은 시뮬레이터에서 인증을 마친 뒤에는 공유 스킴 `Routus-Demo`로도 실행할 수 있습니다.
2. `⌘R`로 실행하고 위치 권한에서 **앱을 사용하는 동안 허용**을 선택합니다.
3. 현재 위치 버튼을 눌러 [seungsu.gpx](seungsu.gpx)의 성수역 좌표(위도 `37.544440`, 경도 `127.056110`)에 위치 마커가 표시되는지 확인합니다.

첫 지도 중심은 성수역입니다. 성수역이 보이는 것만으로는 모의 위치가 적용됐는지 알 수 없습니다.
현재 위치를 기준으로 길찾기를 시작할 때 출발지도 확인하세요.

### 실기기에서 실행

1. iPhone을 Mac에 연결하고 Xcode 실행 대상으로 선택합니다. 기기가 요청하면 컴퓨터 신뢰와 개발자 모드 설정을 완료합니다.
2. `Routus` 타깃의 **Signing & Capabilities**에서 서명할 개발 팀을 선택합니다. 앱 식별자를 변경해야 한다면 먼저 팀에 지도 인증이 가능한 식별자인지 확인합니다.
3. 실제 위치를 사용할 때는 스킴의 위치 시뮬레이션을 끕니다. 토큰이 설정된 개인 스킴으로 `⌘R`을 실행합니다.
4. 지도가 표시되면 앱을 종료하고 홈 화면에서 다시 열어 저장된 인증 정보로 지도가 표시되는지 확인합니다.

시뮬레이터와 실기기는 인증 정보를 공유하지 않습니다. **알림 권한**은 활동 종료 알림을 켤 때 요청합니다. 거부해도 활동은 진행할 수 있습니다.

### 실행 문제 해결

| 증상 | 확인할 내용 |
| --- | --- |
| 카카오맵 패키지를 찾지 못함 | 인터넷 연결을 확인하고 Xcode의 **File → Packages → Resolve Package Versions**를 실행합니다. |
| 지도 접근 권한 안내가 표시됨 | 실행 중인 스킴의 변수 이름과 활성화 여부를 확인합니다. 인증이 거절됐다면 담당자에게 토큰 유효 여부를 확인한 뒤 Xcode에서 다시 실행합니다. |
| 지도 설정을 불러오지 못함 | 네트워크 연결을 확인합니다. 계속 실패하면 팀에 지도 설정 서버 상태를 문의합니다. |
| 데모에서 현재 위치가 다르거나 표시되지 않음 | **Edit Scheme… → Run → Options**에서 **Allow Location Simulation**이 켜져 있고 **Default Location**이 `seungsu`인지 확인합니다. 위치를 거부했다면 앱의 **설정 열기**에서 권한을 변경합니다. |
| 추천 결과가 없음 | 성수 지역인지 확인한 뒤 시간과 예산을 늘립니다. 통신 실패가 표시된 경우에는 연결을 확인하고 재시도합니다. |

## 기능 평가 가이드

### 성수에서 첫 추천 받기

1. 성수 모의 위치에서 **AI 추천**을 엽니다.
2. 남은 시간 **30분**, 1인 예산 **5천**을 선택합니다. 활동 유형은 선택하지 않고 실내 선호는 끕니다.
3. **이 조건으로 추천받기**를 누릅니다. 목록에서 한 곳을 열고 편도 도보 시간과 현장 활동 시간의 합이 30분 이내인지, 필수 비용이 5천 원 이하인지 확인합니다.
4. 후보가 없다면 **60분 · 제한 없음**으로 다시 시도합니다. 영업시간과 조회 시각에 따라 가능한 활동이 달라집니다.

### 추천 조건이 적용되는 기준

[통합 검증표](docs/specs/integration.md#통합-검증표)의 **30분 · 1인 5천 원** 사례입니다. 다른 조건이 같을 때 다음과 같이 판단합니다.

| 확인 항목 | 추천에 포함 | 추천에서 제외 |
| --- | --- | --- |
| 남은 시간 | 편도 도보 5분 + 현장 활동 25분 | 도보가 5분 1초로 늘어나 마감을 1초 초과 |
| 1인 예산 | 무료 또는 필수 비용 5,000원 이하 | 5,001원 이상 또는 비용을 알 수 없는 활동 |
| 영업시간을 확인한 장소 | 마지막 입장 시각에 도착하고 영업 종료 시각까지 활동을 마침 | 입장 마감 후 도착하거나 영업 종료 후에 활동이 끝남 |

추천 상세의 **예상 절약액**은 지금 선택할 수 있는 두 활동의 1인 예상 비용 차이입니다.
예를 들어 4,500원인 카페와 무료 산책이 모두 가능하면 산책을 선택해 4,500원을 아낄 수 있습니다. 실제 결제 할인은 제공하지 않습니다.

### 기능별 확인 순서

| 기능 | 해볼 일 | 기대 결과 |
| --- | --- | --- |
| 지역과 장소 검색 | 기준 지역을 강남으로 바꿨다가 성수로 돌아와 카페를 검색합니다. | 선택한 지역에 맞춰 지도 중심이 바뀌고 검색 결과를 목록과 지도에서 확인할 수 있습니다. |
| 장소 상세 | 검색 결과에서 장소를 선택합니다. | 이름과 주소, 별점 등 장소 정보를 확인할 수 있습니다. |
| 즐겨찾기 | 장소를 두 곳 이상 저장하고 앱을 다시 연 뒤 **즐겨찾기 → 저장한 곳에서 추천받기**를 누릅니다. | 저장한 장소 중 조건에 맞는 곳만 추천합니다. **편집**에서 해제한 장소는 저장 목록에서 사라집니다. |
| 취향 반영 | **마이페이지 → AI 추천 설정**에서 취향 반영을 켜고 다시 끕니다. | 기본값은 꺼짐입니다. 켜면 최근 90일의 즐겨찾기, 완료, 평가, 관심 없음 이력을 기기에서 분석하고 맞춤 추천에 선호 활동 유형을 최대 2개까지 전달합니다. |
| 추가 추천 | 추천이 4곳 이상이면 **더보기**를 누르고, 후보를 모두 본 뒤 새로운 곳을 요청합니다. | 더보기는 받은 후보를 펼칩니다. 새 요청은 이미 본 장소를 제외합니다. |
| 활동 결정 | 추천 상세에서 **이 활동으로 결정하기**를 누르고 종료 알림을 선택합니다. | 출발지와 시간을 다시 확인한 뒤 지도에 진행 중인 활동과 종료 예정 시각이 표시됩니다. |
| 이동 수단 비교 | 장소 상세에서 **길찾기**를 열고 도보·자전거·자동차·대중교통을 전환합니다. | 수단별 경로를 비교할 수 있습니다. 실시간 안내는 도보에서 지원합니다. |
| 도보 길찾기 | 위치 권한을 허용하고 진행 중인 활동의 경로 안내를 시작한 뒤 안내를 종료합니다. | 지도에 경로가 표시됩니다. 안내를 종료해도 활동은 진행 중으로 남습니다. |
| 종료 알림 | **종료 5분 전**으로 설정하고 경로 안내를 종료한 상태에서 알림을 엽니다. | 알림을 연 시각이 종료 예정 시각보다 이르면 활동 관리 메뉴가, 정각부터는 완료 입력 화면이 열립니다. |
| 활동 완료 | 진행 카드에서 **활동 완료 또는 취소**를 선택하고 실제 활동 시간(1~180분)과 평가를 입력한 뒤 **활동 완료하고 저장**을 누릅니다. | 진행 카드가 사라지고 완료 기록이 한 건 생깁니다. 지출을 비워 두면 지출 집계에서 제외하고, 0원은 무료 활동으로 집계합니다. |
| 기록과 통계 | 마이페이지에서 **내 활동 기록**과 **월간 요약**을 엽니다. | 방금 완료한 활동과 해당 월의 집계를 확인할 수 있습니다. |
| 다크 모드 | **마이페이지 → 테마 → 다크**를 선택하고 지도, 결과 목록, 상세 화면을 엽니다. | 배경과 글자, 선택 상태를 구분할 수 있습니다. |

### 추천 결과가 예상과 다를 때

- **조건 기준 추천**이 표시되면 AI가 순위를 정하지 못한 경우입니다. 시간과 예산을 통과한 후보에서 계속 선택할 수 있습니다.
- **조건에 맞는 장소가 없어요**가 표시되면 시간을 늘리거나 예산을 조정합니다. 남은 시간이 7분 이상이면 이동 없이 할 수 있는 활동도 안내합니다.
- **도보 시간 확인을 마치지 못했어요**가 표시되면 검사가 끝나지 않은 상태입니다. 마감 전에 다시 시도하세요. 일부 경로만 확인한 경우에는 확인된 후보와 안내 문구가 함께 표시됩니다.

[추천 응답 예시 10종](docs/specs/recommendation-cases.json)과 [상황별 기대 동작](docs/specs/integration.md)을 대조하면 같은 조건에서 응답에 따라 화면이 어떻게 달라지는지 확인할 수 있습니다.

### 데모 데이터와 제약 사항

- 시연은 **성수·강남**을 중심으로 준비했습니다. 저장소의 [장소 데이터](backend/data/places.json) 333곳 중 330곳은 가상 장소입니다. 전체 별점과 리뷰 수는 시연용이며 가상 장소의 주소는 실제 위치와 다를 수 있습니다.
- 서버에 배포된 데이터와 저장소의 데이터는 다를 수 있습니다. 추천 순서와 장소명은 고정된 정답이 아닙니다.
- 지도 인증을 마쳐도 검색과 경로 조회에는 네트워크가 필요합니다. 처음 설치한 기기에서 홈 화면으로만 실행하면 개발용 토큰이 전달되지 않습니다.
- 로그인과 계정 연동은 이번 평가 범위에서 제외합니다. 즐겨찾기와 활동 기록은 동일한 기기에서 확인하세요.

## 기술과 구현

### 기술 스택

| 영역 | 기술과 역할 |
| --- | --- |
| 화면 | Swift, UIKit, Storyboard, Auto Layout으로 화면과 사용자 입력을 구성합니다. |
| 지도와 위치 | Kakao Maps SDK로 지도와 경로를 표시하고 Core Location으로 출발지를 확인합니다. |
| 기기 저장 | Core Data에 즐겨찾기, 파일에 활동 기록, Keychain에 지도 인증 정보를 저장합니다. |
| 종료 알림 | UserNotifications로 사용자가 고른 시각에 한 번 알립니다. |
| 서버 | URLSession으로 요청을 보내고 AWS API Gateway와 Lambda가 처리합니다. 장소와 행사 데이터는 S3에서 읽습니다. |
| 추천과 외부 데이터 | 카카오 API로 지역과 경로를 조회하고 Open-Meteo로 날씨를 확인합니다. Gemini가 조건을 통과한 후보에서 활동을 고릅니다. |

### 시스템 구성

```mermaid
flowchart LR
    App["Routus iOS"] -->|검색과 추천| API["API Gateway"]
    API --> Lambda["AWS Lambda"]
    Lambda --> S3["S3 장소와 행사"]
    Lambda --> Kakao["카카오 지역과 도보 경로"]
    Lambda --> Weather["Open-Meteo"]
    Lambda --> AI["Gemini"]
    App -->|최초 인증과 갱신| Config["지도 설정 서비스"]
    App --> SDK["Kakao Maps SDK"]
```

서버는 예산과 영업 조건을 먼저 확인하고 도보 경로와 현장 활동 시간을 반영해 마감 전까지 가능한 후보를 추립니다.
추천은 최대 10곳이며 앱에서 처음 3곳을 보여줍니다. 활동을 결정할 때는 실제 출발지와 남은 시간을 다시 확인합니다.
종료 알림을 열거나 목적지에 도착해도 자동으로 완료 처리하지 않습니다.

### MVVM-C 화면 구조

```mermaid
flowchart LR
    View["Storyboard와 ViewController"] -->|사용자 입력| VM["ViewModel"]
    VM -->|화면 상태| View
    View -->|전환 준비| C["Coordinator"]
    C -->|데이터 전달| Next["다음 화면"]
    VM -->|조회와 저장| S["서비스와 저장소"]
    S -->|모델과 처리 결과| VM
```

ViewController는 스토리보드와 함께 화면을 담당합니다. ViewModel은 검색 조건과 결과 등 화면 상태를 관리하고,
Coordinator는 화면 전환과 데이터 전달을 준비합니다. 예를 들어 검색 결과는 메인 지도의 상태를 공유하므로
목록을 닫고 지도로 돌아갈 때 같은 ViewModel을 사용합니다.

### 데이터 관계도

장소 한 곳에는 여러 행사와 활동이 연결됩니다. 즐겨찾기는 기기에서 장소별로 한 건만 저장하고,
같은 활동을 여러 번 완료하면 실행별로 기록을 남깁니다. 아래 논리적 ERD(개체 관계도)는 서버와 기기 데이터를 연결하는 식별자를 보여줍니다.

[![Routus 장소·행사·활동·즐겨찾기 관계도](docs/erd/Routus-ERD.png)](docs/erd/Routus-ERD.png)

[제출용 PDF](docs/erd/Routus-ERD.pdf) · [데이터 정의서](docs/erd/data-dictionary.md) · [draw.io 편집 원본](docs/erd/Routus-ERD.drawio)

### 프로젝트 구조

```text
Routus/
├── Routus.xcodeproj      Xcode 프로젝트
└── Routus/
    ├── App/              앱 시작과 서비스 연결
    ├── Features/         기능별 화면, 상태, 화면 전환
    │   ├── MainMap/      메인 지도와 검색 결과
    │   ├── PlaceSearch/  장소 검색
    │   ├── RegionSelection/ 지역 선택
    │   ├── Recommendations/ 추천 조건과 상세
    │   ├── Favorites/    즐겨찾기
    │   ├── PlaceDetail/  장소 상세
    │   ├── WalkingDirections/ 도보 길찾기
    │   ├── Activity/     활동 결정, 완료, 기록, 월간 요약
    │   └── MyPage/       마이페이지
    ├── Services/         네트워크, 위치, 지도 설정, 알림과 저장
    ├── Shared/           공통 모델과 UI, 도구
    └── Resources/        이미지, 글꼴, 번역과 샘플 데이터
```

주요 기능만 표시했습니다. 각 기능은 필요한 역할에 따라 `View`, `ViewModel`, `Coordinator`, `Model`, `Data`로 나눕니다.
저장소 루트의 [backend](backend/)에는 서버 코드와 데이터, [Tests](Tests/)에는 앱 검증 코드가 있습니다.

## 테스트와 검증

저장소 루트에서 실행합니다. 첫 번째 검사는 Python 3, 나머지는 Xcode가 설치된 Mac이 필요합니다.
아래 검사는 개발용 토큰이나 실기기 없이 실행할 수 있습니다.

```bash
python3 -m backend.validate_demo_data
bash Tests/ActivityTiming/run.sh
bash Tests/RecommendationsFavorites/run.sh
bash Tests/MonthlySummary/run.sh
bash Tests/ActivityIntegration/run.sh
bash Tests/WalkingGuidance/run.sh
```

| 검사 | 2026년 12월 22일 로컬 실행 결과 |
| --- | --- |
| 데모 데이터 | 장소 333곳과 행사 13건 검증 통과 |
| [추천 후보](backend/tests/test_activity_candidates.py) | 16건 통과. 예산 상한, 비용 미상, 입장·종료 마감과 저장 장소 범위 확인 |
| [활동 시간](Tests/ActivityTiming/Checks.swift) | 도보 시간 변경, 입장 마감, 정확히 30분인 일정과 마감 초과 판정 통과 |
| [추천과 즐겨찾기](Tests/RecommendationsFavorites/) | 취향 반영 동의, 필터 유지, 완료 중복 방지와 저장 실패 복구 통과 |
| [월간 요약](Tests/MonthlySummary/Checks.swift) | 서울 기준 월 구분, 첫 방문, 지출 합계와 빈 기록 검사 통과 |
| [활동 일정 통합](Tests/ActivityIntegration/README.md) | 마감 경계, 일정 변경과 복원, 알림 재시도, 직접 완료 및 예약 해제 통과 |
| [도보 안내](Tests/WalkingGuidance/README.md) | 115건 중 115건 통과 |

추천 후보 16건은 [백엔드 테스트 환경](docs/specs/backend-demo.md#6-aws-없이-백엔드-자동-테스트-실행)에서
`boto3`를 설치한 뒤 해당 환경의 Python으로 `python3 -m unittest backend.tests.test_activity_candidates`를 별도 실행했습니다.
고정된 시각과 예시 데이터로 판정 기준을 검사하며, 운영 중인 서버에 요청을 보내지 않습니다.

활동 일정 검사는 도보 응답과 기기 알림 센터를 테스트용으로 대체합니다.
실제 지도 인증과 알림 수신은 위의 기기별 절차로 별도 확인해야 합니다.
이동 중 동작은 [경로 재생](Tests/WalkingGuidance/Simulation/README.md)과 [실제 보행 검증](Tests/WalkingGuidance/Field/README.md)을 참고하세요.

### 검증 중 확인한 문제와 대응

- **알림 상태 조회 지연** — iOS 27.3 시뮬레이터에서 개발용 알림 상태 조회 두 건이 응답을 기다리다 실패한 [기록](Tests/WalkingGuidance/MainMapIntegration.md)이 있습니다. 같은 증상이 생기면 [통합 검사 안내](Tests/ActivityIntegration/README.md)에 따라 iOS 26.5 시뮬레이터에서 비교합니다.
- **폴더 이동 후 테스트 경로 불일치** — 일부 검사는 Swift 파일 경로를 직접 지정합니다. 기능별 폴더로 옮기면서 스크립트와 샘플 참조도 함께 수정했고, 이후 이동 시 확인할 항목을 [작업 규칙](AGENTS.md)에 추가했습니다.

## 팀과 프로젝트 관리

### 팀원 소개 및 개인별 회고

팀원 사진과 이름을 누르면 GitHub 프로필로, 담당 역할을 누르면 해당 기능의 작업 명세로 이동합니다.

| 팀원 | 담당 역할 | 👍 잘한 점 | 💭 아쉬운 점 | 🚀 다음에 시도할 점 |
| :---: | :--- | :--- | :--- | :--- |
| <a href="https://github.com/Hoon94"><img src="https://avatars.githubusercontent.com/u/43189761?v=4" width="80" alt="이대훈 프로필"><br><strong>이대훈</strong></a> | [백엔드](docs/specs/backend-ios-network.md) | AWS Lambda와 S3로 백엔드를 구축하고 AI 추천을 iOS 앱에 연결했다. 실제 테스트를 바탕으로 응답 속도와 추천 품질을 개선했고, 자동 테스트와 위키로 협업을 도왔다. | 초기에 API 명세와 데이터 구조를 충분히 설계하지 못해 수정이 반복됐다. 백엔드 구현에 집중하다 보니 앱과 통합하는 데 예상보다 오래 걸렸다. | 팀원들과 데이터 구조와 API 명세를 먼저 정하겠다. S3 기반 데이터 관리를 PostgreSQL로 옮겨 검색 효율을 높이겠다. 배포 자동화와 예외 상황 테스트도 강화하겠다. |
| <a href="https://github.com/j7j5j3-lab"><img src="https://avatars.githubusercontent.com/u/356027492?v=4" width="80" alt="구진성 프로필"><br><strong>구진성</strong></a> | [메인 지도와 앱 통합](docs/specs/main-map-integration.md) | 카카오맵 SDK로 현재 위치, 장소 검색, 카테고리별 마커를 구현했다. 지도에 AI 추천, 장소 상세, 즐겨찾기를 연결하고 화면 전환과 하단 시트 동작을 반복 점검했다. | 화면 전환과 상태 관리 설계가 부족해 수정이 반복됐다. 기능을 합칠 때 코드 충돌과 화면 간 데이터 전달 문제를 해결하는 데 시간이 많이 들었다. | 화면 전환과 데이터 전달 방식을 팀과 먼저 정하겠다. 화면 이동을 Coordinator에 맡겨 화면 간 의존성을 줄이고, 통합 테스트로 다양한 예외 상황을 점검하겠다. |
| <a href="https://github.com/yangstudio95-beep"><img src="https://avatars.githubusercontent.com/u/371758525?v=4" width="80" alt="양전관 프로필"><br><strong>양전관</strong></a><br>👑 팀장 | [장소 검색·지역 선택·결과 목록·월간 요약](docs/specs/search-region-results.md) | 팀원별 역할과 공통 구현 규칙을 정리했다. MVVM-C 구조를 적용해 화면 표시, 상태 관리, 화면 전환의 책임을 분리했다. | 초기 기획과 설계에 시간이 많이 들어 실제 구현 시간이 부족했다. 기능을 연결하면서 미처 고려하지 못한 예외 상황도 발견했다. | 핵심 기능을 먼저 구현하고 점진적으로 완성도를 높이겠다. 개발 중에도 기능을 자주 합쳐 테스트하고 문제를 일찍 발견하겠다. |
| <a href="https://github.com/preview-bunny"><img src="https://avatars.githubusercontent.com/u/349170971?v=4" width="80" alt="김지혜 프로필"><br><strong>김지혜</strong></a> | [추천과 즐겨찾기](docs/specs/recommendations-favorites.md) | 추천부터 즐겨찾기, 활동 완료, 기록과 통계까지 연결했다. 샘플 데이터로 선행 작업을 기다리지 않고 개발했다. 팀 피드백으로 로딩 애니메이션, 미니 지도, 알림 메시지를 개선했고 작업별 PR에 전후 화면과 영상을 남겼다. | 화면 간 데이터 연동과 예외 처리를 뒤늦게 수정했다. 미리보기에서는 놓친 문제가 통합 후 드러났다. 다크 모드와 큰 글씨 대응, 공통 화면의 작업 범위와 병합 순서 조율도 늦었다. | 개발 전에 무엇을 같은 항목으로 볼지, 변경 결과를 어느 화면까지 반영할지, 실패하면 어떤 상태를 유지할지 먼저 정하겠다. |
| <a href="https://github.com/imtaeminjeon"><img src="https://avatars.githubusercontent.com/u/73812199?v=4" width="80" alt="전태민 프로필"><br><strong>전태민</strong></a> | [장소 상세와 길찾기](docs/specs/place-detail-walking-route.md) | 장소 상세부터 길찾기, 도보 내비게이션, 활동 종료 알림까지 사용자 흐름을 연결했다. GPS 오차와 경로 이탈을 고려해 자동 테스트를 마련했고, GitHub 접근 장애 때 팀과 누락된 작업을 복구했다. | 초기에 사용자 시나리오를 구체화하지 못해 수정이 반복됐다. 시뮬레이터 중심으로 테스트해 실제 도보 환경에서 GPS와 알림을 충분히 검증하지 못했다. | 사용자 흐름과 예외 상황을 먼저 설계하고 실기기 현장 테스트와 성능 개선 시간을 확보하겠다. AI 개발 도구를 쓸 때도 구현 원리를 이해하고 검증 기준을 미리 정하겠다. |

### 협업 방식과 관련 문서

최신 `develop`에서 작업 브랜치를 만들고 변경 사항을 PR로 검토한 뒤 병합합니다.
커밋은 Conventional Commits 형식을 따르며 영문 제목과 한글 본문을 사용합니다.

- [Swift 코드와 브랜치 규칙](AGENTS.md) · [5인 통합 기준](docs/specs/integration.md)
- [기획 자료](docs/planning/routus-integrated-plan.html) · [사용자 흐름](docs/planning/user-flow.md) · [화면 명세](docs/specs/screens.md)
- [앱과 서버의 공통 계약](docs/specs/shared-contract.md) · [추천 응답 예시](docs/specs/recommendation-cases.json) · [백엔드 배포와 검증](docs/specs/backend-demo.md)
- [전체 개발 문서 목차](docs/README.md)

### 회고와 다음 과제

도보 안내를 끝내는 시점과 실제 활동을 끝내는 시점은 다릅니다. 두 동작을 분리해 사용자가 직접 완료한 활동만 통계에 반영했습니다.
앞으로는 개인 스킴 없이 처음 설치한 기기에서도 지도를 인증할 수 있는 배포 절차를 마련하고,
실기기에서 출발지 변경과 종료 알림 수신을 함께 검증하는 범위를 넓힐 계획입니다.
