# Routus 개발 문서

**2026.12.19 문서 기준 · 12.21 통합본 고정 · 12.22 발표**
기존 앱에서 남은 시간과 1인 예산을 기준으로 활동을 고르고, 원하는 경우 종료 알림까지 설정하는 흐름을 구현한다. 문서의 완료 기준은 검증할 목표다. 로그인·출시·실제 장소 수집은 제외한다.

[개발용 지도 설정 API](specs/map-configuration.md)에서 전용 Lambda 배포와 개인 토큰 발급·폐기 방법을 확인한다.

## 추천 상세 확장 계획 · 12월 19일

목록에서는 짧은 이유로 후보를 훑고, 상세에서는 지금 이 활동이 맞는 이유와 시간을 쓰는 방법을 확인한다. **구현 예정**이며 12월 21일 통합에서는 기존 추천 검색과 활동 결정 흐름을 먼저 검증한다.

- 기획과 화면을 검토할 때는 [온기 쉼터 문구 네 가지와 최종안](planning/routus-integrated-plan.html#detail-story) → [사용 흐름](planning/user-flow.md#detail-flow) → [화면 기준](specs/screens.md#detail-ui) 순으로 읽는다.
- 구현할 때는 [통신 설계](specs/implementation-spec.html#detail-api) → [공통 계약 초안](specs/shared-contract.md#detail-contract) → [네트워크 검증과 상세 작업 순서](specs/backend-ios-network.md#detail-work) → [팀 인계](specs/integration.md#detail-team)를 확인한다.

## 먼저 읽을 문서

1. [통합 기획과 화면 체험](planning/routus-integrated-plan.html) · [사용자 흐름](planning/user-flow.md)에서 변경 목적과 사용 예시를 본다.
2. [화면 구현 명세](specs/screens.md)는 화면·전환·복귀의 기준이다. [공통 구현 계약](specs/shared-contract.md)은 앱과 서버의 자료형·단위·상태를 정의한다.
3. [5인 통합 기준](specs/integration.md)에서 파일 담당자·작업 순서·검증표를 확인한다. [구현 설계 HTML](specs/implementation-spec.html)에서 전체 구조를 한눈에 볼 수 있다.
4. [추천 목록 10종](specs/recommendation-cases.json), [추천 상세 10종](specs/recommendation-detail-cases.json)과 [상황별 화면 예시](planning/routus-integrated-plan.html#cases)로 같은 입력과 결과를 재현한다. [데모 배포와 검증](specs/backend-demo.md)은 기존 검증 기록과 신규 확인 절차를 구분한다.

## 담당별 개발 명세

- [백엔드·iOS 네트워크](specs/backend-ios-network.md)
- [① 메인 지도·앱 통합](specs/main-map-integration.md)
- [② 검색·지역·결과](specs/search-region-results.md)
- [③ 추천·즐겨찾기·활동 기록](specs/recommendations-favorites.md)
- [④ 상세·도보·알림](specs/place-detail-walking-route.md)

## 참고 자료

- [iOS 공통 Keychain 저장소와 자동 검사](../Tests/KeychainStorage/README.md)
- [iOS 지도 설정 서비스와 개인 Scheme 설정](specs/ios-map-configuration.md)
- [프로젝트 작업 규칙](../AGENTS.md) · [도보 안내 자동화](../Tests/WalkingGuidance/README.md) · [경로 재생](../Tests/WalkingGuidance/Simulation/README.md) · [현장 검증](../Tests/WalkingGuidance/Field/README.md)
- [기존 HTML 시안](design/app-preview.html) · [화면별 디자인 참고](design/screen-reference.html)는 시각 자료로 보존한다. 로그인·종전 추천 방식이 표시되어도 현재 화면 명세를 따른다.
- [자투리 시간](planning/routus-integrated-plan.html#c7) · [대기 경험](planning/routus-integrated-plan.html#c8) · [가성비](planning/routus-integrated-plan.html#c11)는 통합 기획서에서 확인한다. 기존 제안의 반영 범위는 [원본 반영표](planning/routus-integrated-plan.html#c21)에 정리했다.
