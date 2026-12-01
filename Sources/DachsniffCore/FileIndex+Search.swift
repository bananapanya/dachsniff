import Foundation

extension FileIndex {
    /// 이름으로 찾는다. 인덱스 전체를 여러 스레드로 훑고, 조건에 맞는 전체 수와 요청한 페이지를 돌려준다.
    ///
    /// 갱신과 동시에 불러도 된다(읽기 잠금을 잡는 동안 갱신은 기다린다). 다음 페이지도 같은 방법으로 다시
    /// 검색한다. 같은 키로 정렬하므로 그 사이 인덱스가 바뀌지 않았다면 페이지가 이어진다.
    ///
    /// - Throws: `cancellation`이 취소되면 `SearchError.cancelled`.
    public func search(_ query: SearchQuery, cancellation: SearchCancellation? = nil) throws -> SearchPage {
        if cancellation?.isCancelled == true { throw SearchError.cancelled }
        return try read { store in
            try IndexSearcher.search(query, in: store, cancellation: cancellation)
        }
    }
}
