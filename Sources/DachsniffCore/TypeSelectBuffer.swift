import Foundation

/// 키보드로 이름 앞부분을 쳐서 항목을 고르는 기능(type-select)의 입력 버퍼와 찾기 규칙.
///
/// 마지막 입력 뒤 `timeout`이 지나면 새 검색어로 시작한다.
public struct TypeSelectBuffer {
    public var timeout: TimeInterval
    public private(set) var query = ""
    private var lastInput: Date?

    public init(timeout: TimeInterval = 1.0) {
        self.timeout = timeout
    }

    /// 입력을 덧붙이고 지금 검색어를 돌려준다.
    public mutating func append(_ text: String, at now: Date = Date()) -> String {
        if let lastInput, now.timeIntervalSince(lastInput) > timeout {
            query = ""
        }
        query += text
        lastInput = now
        return query
    }

    public mutating func reset() {
        query = ""
        lastInput = nil
    }

    /// 검색어로 고를 항목의 위치. `names`는 표시 순서다.
    ///
    /// 이름이 검색어로 시작하는(대소문자·발음 구별 기호·전각/반각 무시) 첫 항목을 고른다.
    /// 그런 항목이 없으면 이름순으로 검색어 바로 뒤에 오는 항목을 고른다(Finder와 같다).
    ///
    /// 입력란 밖에서는 한글이 조합되지 않고 누른 자모대로 온다("한" → "ㅎㅏㄴ"). 그래서 한글 검색어는 이름도 자모로 풀어 견준다.
    public static func bestMatch(for query: String, in names: [String]) -> Int? {
        guard !query.isEmpty else { return nil }
        let typed = HangulKeystrokes.expand(query)
        guard typed == query, !HangulKeystrokes.containsJamo(query) else {
            return match(typed, in: names.map(HangulKeystrokes.expand))
        }
        return match(query, in: names)
    }

    private static func match(_ query: String, in names: [String]) -> Int? {
        let options: String.CompareOptions = [.anchored, .caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        if let prefixed = names.firstIndex(where: { $0.range(of: query, options: options) != nil }) {
            return prefixed
        }
        var best: Int?
        for (index, name) in names.enumerated() where name.localizedStandardCompare(query) == .orderedDescending {
            if let current = best, names[current].localizedStandardCompare(name) != .orderedDescending { continue }
            best = index
        }
        return best
    }
}
