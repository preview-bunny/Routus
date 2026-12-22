import Foundation

/// 실제 통신 없이 목록 사례와 연결된 한 가지 상세 요청과 응답을 재생한다.
struct SampleRecommendationDetailService {
  /// 재생할 사례의 요청이다. 요약과 서명은 실제 서버에 전송할 수 없는 예시다.
  let request: RecommendationDetailRequest
  /// 상세 설명의 대상과 비교 후보를 제공하는 기존 목록 사례다.
  let searchCaseID: String
  /// 재생할 HTTP 상태 코드다.
  private let status: Int
  /// 실제 응답과 동일한 디코더로 읽을 상세 본문이다.
  private let data: Data

  /// 앱 리소스 또는 검사에서 지정한 파일에서 상세 사례를 읽는다.
  ///
  /// - Parameters:
  ///   - caseID: 상세 예시 문서에 정의한 사례 식별자다.
  ///   - fileURL: 별도 검사용 파일이며 생략하면 앱에 포함된 예시를 사용한다.
  /// - Throws: 파일을 읽지 못하거나 요청과 응답 형식이 잘못되면 발생한다.
  init(caseID: String, fileURL: URL? = nil) throws {
    guard
      let url = fileURL ?? Bundle.main.url(
        forResource: "recommendation-detail-cases",
        withExtension: "json"
      )
    else {
      throw CocoaError(.fileReadNoSuchFile)
    }

    /// 요청과 성공 또는 오류 본문을 담은 공통 문서다.
    let document = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    guard
      let root = document as? [String: Any],
      let cases = root["cases"] as? [[String: Any]],
      let example = cases.first(where: { $0["id"] as? String == caseID }),
      let searchCaseID = example["searchCaseID"] as? String,
      let request = example["request"] as? [String: Any],
      let status = example["status"] as? Int,
      let body = example["body"] as? [String: Any]
    else {
      throw CocoaError(.fileReadCorruptFile)
    }

    self.request = try JSONDecoder().decode(
      RecommendationDetailRequest.self,
      from: JSONSerialization.data(withJSONObject: request)
    )
    self.searchCaseID = searchCaseID
    self.status = status
    self.data = try JSONSerialization.data(withJSONObject: body)
  }
}

/// 예제 데이터에서 추천 상세 정보를 조회한다.
extension SampleRecommendationDetailService: RecommendationDetailService {
  /// 사례에 지정한 요청만 재생하며 다른 선택에 이전 설명을 반환하지 않는다.
  ///
  /// - Parameter request: 재생하려는 검색 요약과 선택 정보다.
  /// - Returns: 해당 사례의 상세 설명이다.
  /// - Throws: 취소, 요청 불일치 또는 예시에 지정된 상세 오류가 발생한다.
  func detail(_ request: RecommendationDetailRequest) async throws -> RecommendationDetail {
    try Task.checkCancellation()

    guard
      request == self.request
    else {
      throw RecommendationDetailError.invalidRequest
    }

    return try RecommendationDetail.decode(status: self.status, data: self.data, for: request)
  }
}
