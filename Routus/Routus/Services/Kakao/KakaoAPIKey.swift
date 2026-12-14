import Foundation

/// 카카오 API 키. 이 파일은 `.gitignore`에 등록돼 있다.
nonisolated enum KakaoAPIKey {
  /// 카카오 로컬·길찾기 REST API 키.
  static let restAPIKey = "d8af9f83adc85626b595b81e5b32e75e"

  /// 카카오맵 SDK용 네이티브 앱 키. 카카오 개발자 콘솔의 [앱 > 플랫폼 키]에서 확인해 넣는다.
  /// 비어 있으면 지도 영역에 안내 문구를 표시한다.
  static let nativeAppKey = "c99c74c8d3270be153cb2c4d78f0c495"
}
