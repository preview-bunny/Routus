# Routus

## 프로젝트 소개

**남은 시간과 1인 예산으로 지금 가능한 활동을 고르는 iPhone 앱입니다.** 30분과 5천 원이 있다면 걸어서 5분, 휴식 20분, 필수 지출 4,500원인 활동을 무료 전시와 비교할 수 있습니다.

[통합 기획과 화면 체험](docs/planning/routus-integrated-plan.html) · [개발 문서 목차](docs/README.md) · [5인 통합 기준](docs/specs/integration.md)

2026년 12월 22일 발표를 준비하는 기존 Routus 프로젝트입니다. 아래 변경 목표와 실제 검증 결과는 구분합니다. 출시와 계정 연동은 이번 범위에서 제외합니다.

## 팀 구성

백엔드·iOS 네트워크, ① 지도·통합, ② 검색·결과·월간 요약 화면, ③ 추천·즐겨찾기·활동 기록, ④ 상세·도보·알림으로 나눕니다. [파일 담당표](docs/specs/integration.md#파일-담당표)를 기준으로 연결합니다.

## 기술 스택
- Swift
- UIKit
- Storyboard
- Auto Layout
- Core Data
- AWS API Gateway, Lambda, S3
- Gemini API, 카카오맵·도보 경로, Open-Meteo 날씨

## 개발 및 협업 도구
- Xcode
- GitHub
- Fork
- GitHub Projects

## 개발 요구사항
- iPhone 세로 화면 지원
- 다크 모드 지원
- 데이터 영구 저장
- 코드 컨벤션 준수

## 시뮬레이터 위치 설정

[seungsu.gpx](seungsu.gpx)를 Xcode의 위치 시뮬레이션에 사용하면 위도 `37.544440`, 경도 `127.056110`을 테스트 위치로 사용합니다.

1. Xcode에서 `Product → Scheme → Edit Scheme… → Run → Options`를 엽니다.
2. `Allow Location Simulation`을 켜고 `Default Location`에서 `seungsu`를 선택합니다.
3. 처음 실행할 때 iOS 위치 권한 팝업에서 `앱을 사용하는 동안 허용`을 선택합니다. 이전에 거부했다면 앱의 `설정 열기`에서 위치 접근을 허용합니다.

[Apple 공식 문서 — Xcode 실행 스킴 설정](https://developer.apple.com/documentation/xcode/customizing-the-build-schemes-for-a-project)

## 주요 기능과 발표 목표

- 기존 지도, 장소·주변 검색, 즐겨찾기와 길찾기를 유지합니다. 로그인 없이 시작합니다.
- 서버가 가상 장소 330곳에서 시간·영업·비용을 확인하고 Gemini가 검증된 후보 중 최대 10곳을 선택합니다. 처음 3곳을 보여주고 나머지는 추가 요청 없이 펼칩니다.
- 새로운 곳을 요청할 때 본 장소를 제외합니다. 즐겨찾기에서도 현재 조건으로 다시 추천받습니다.
- 활동을 결정하면 예상 종료 시각을 계산합니다. 알림을 선택할 수 있고 직접 완료한 기록만 통계에 반영합니다. 취향 반영은 기본적으로 꺼져 있습니다.

## 프로젝트 구조

- `Routus/`에 iOS 앱을 둡니다.
- `backend/`에 Lambda 코드, 성수·강남 데모 데이터와 자동 테스트를 둡니다.
- [팀 문서 목차](docs/README.md)에서 구현 명세와 기획 자료를 확인할 수 있습니다.
- [백엔드 데모 배포와 검증](docs/specs/backend-demo.md)에 AWS와 iOS 연결 절차가 있습니다.

## 협업 규칙

[작업 규칙](AGENTS.md)에 따라 `develop`에서 담당 작업을 분기하고 검토 후 통합합니다. [공통 계약](docs/specs/shared-contract.md)과 [응답 사례](docs/specs/recommendation-cases.json)를 먼저 맞춥니다. 서버의 이전·신규 요청 호환을 확인한 뒤 앱에서 새 형식을 사용합니다.

## 실행 화면과 검증

[기획 시안](docs/planning/routus-integrated-plan.html#demo)은 모의 화면입니다. 실측 결과는 [통합 검증표](docs/specs/integration.md#통합-검증표) 기준으로 구분해 기록합니다. 시뮬레이터의 성수 GPX 위치와 첫 지도 중심인 성수역은 서로 다른 용도입니다.

## 프로젝트 회고

발표 후 실제 선택 시간, 도보 조회 횟수, 실패 복구와 팀 통합 과정에서 확인한 내용을 기록합니다.
