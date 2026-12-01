import Foundation

/// 칸 안 검색(⌘F)의 조건과, 그 조건으로 어디에 물을지에 대한 결정.
///
/// - Spotlight에는 항상 묻는다(`SpotlightQueryString`).
/// - 범위가 이 폴더이고 이름만 찾을 때는 퀵서치 색인에도 묻는다. Spotlight가 그 폴더를 색인하지 않거나
///   (색인 꺼짐, 외장 볼륨) 느려도 바로 결과가 나오게 하려는 것이다. 와일드카드(`*`, `?`)는 색인이 모르므로 묻지 않는다.
public struct PaneSearchRequest: Equatable {
    public enum Scope: Equatable {
        /// 이 폴더와 그 아래 전부.
        case folder(URL)
        /// 이 Mac 전체(Spotlight만).
        case thisMac
    }

    public var text: String
    public var scope: Scope
    public var includesContent: Bool
    /// 이 태그가 붙은 항목만(사이드바의 태그 누르기). 낱말이 있으면 둘 다 맞아야 한다. 색인은 태그를 모르므로 Spotlight만 묻는다.
    public var tag: FinderTag?

    public init(text: String, scope: Scope, includesContent: Bool, tag: FinderTag? = nil) {
        self.text = text
        self.scope = scope
        self.includesContent = includesContent
        self.tag = tag
    }

    /// 조건이 될 낱말도 태그도 없는지. 비어 있으면 검색하지 않고 폴더 목록을 보여 준다.
    public var isEmpty: Bool {
        tag == nil && SpotlightQueryString.make(text: text, includesContent: includesContent) == nil
    }

    /// Spotlight에 물을 질의 문자열. 비어 있으면 nil.
    public var spotlightQuery: String? {
        let words = SpotlightQueryString.make(text: text, includesContent: includesContent)
        guard let tag else { return words }
        let tagClause = SpotlightQueryString.tagQuery(for: tag)
        return words.map { "\(tagClause) && \($0)" } ?? tagClause
    }

    /// 퀵서치 색인에도 물을지.
    public var usesIndex: Bool {
        guard tag == nil, case .folder = scope, !includesContent, !isEmpty else { return false }
        return !SpotlightQueryString.terms(in: text).contains(where: SpotlightQueryString.hasWildcards)
    }

    /// 색인에 물을 질의. 색인을 쓰지 않는 조건이면 nil.
    /// - Parameter canonicalFolder: 범위 폴더의 실제 경로(심볼릭 링크를 푼 형태). 색인은 이 형태로 비교한다.
    public func indexQuery(canonicalFolder: String, includeHidden: Bool, limit: Int) -> SearchQuery? {
        guard usesIndex else { return nil }
        // 따옴표로 묶은 낱말도 색인에는 낱말별 AND로 묻는다(Spotlight보다 조금 넓다).
        let words = SpotlightQueryString.terms(in: text).joined(separator: " ")
        return SearchQuery(
            text: words, underPath: canonicalFolder, includeHidden: includeHidden,
            sort: .relevance, offset: 0, limit: limit
        )
    }
}
