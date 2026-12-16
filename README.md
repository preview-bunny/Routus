# Routus

## 프로젝트 소개

Routus는 자투리 시간에 주변에서 할 수 있는 활동과 장소를 찾는 iPhone 앱입니다. 키워드·주변 검색, 조건 기반 추천, 즐겨찾기, 도보 길찾기를 제공합니다.

## 팀원
추후 작성 예정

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

`Routus` 실행 스킴의 기본 위치는 [성수.gpx](성수.gpx)에 지정되어 있습니다. Xcode에서 iOS 시뮬레이터를 선택하고 실행하면 위도 `37.544440`, 경도 `127.056110`을 테스트 위치로 사용합니다.

1. Xcode에서 `Product → Scheme → Edit Scheme… → Run → Options`를 엽니다.
2. `Allow Location Simulation`을 켜고 `Default Location`에서 `성수`를 선택합니다.
3. 처음 실행할 때 iOS 위치 권한 팝업에서 `앱을 사용하는 동안 허용`을 선택합니다. 이전에 거부했다면 앱의 `설정 열기`에서 위치 접근을 허용합니다.

[Apple 공식 문서 — Xcode 실행 스킴 설정](https://developer.apple.com/documentation/xcode/customizing-the-build-schemes-for-a-project)

## 주요 기능
추후 작성 예정

## 프로젝트 구조

- `Routus/`에 iOS 앱을 둡니다.
- `backend/`에 Lambda 코드, 성수동 데모 데이터와 자동 테스트를 둡니다.
- [팀 문서 목차](docs/README.md)에서 구현 명세와 기획 자료를 확인할 수 있습니다.
- [백엔드 데모 배포와 검증](docs/specs/backend-demo.md)에 AWS와 iOS 연결 절차가 있습니다.

## 협업 규칙
추후 작성 예정

## 실행 화면
추후 작성 예정

## 프로젝트 회고
추후 작성 예정
