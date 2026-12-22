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
        guard let typed = HangulKeystrokes.query(query) else { return match(query, in: names) }
        return match(typed, in: names.map(HangulKeystrokes.expand))
    }

    /// 표의 type-select가 고를 줄: `start`부터 아래로, 끝에서 처음으로 돌아 `end` 앞까지(둘이 같으면 한 바퀴)에서
    /// 검색어로 시작하는 첫 이름. 이름이 없는 줄(그룹 머리글)은 건너뛴다. 맞는 이름이 없으면 nil.
    public static func nextMatch(for query: String, from start: Int, to end: Int, count: Int, name: (Int) -> String?) -> Int? {
        guard !query.isEmpty, (0..<count).contains(start) else { return nil }
        let typed = HangulKeystrokes.query(query)
        var row = start
        repeat {
            if let name = name(row), hasPrefix(typed == nil ? name : HangulKeystrokes.expand(name), typed ?? query) { return row }
            row = (row + 1) % count
        } while row != end && row != start
        return nil
    }

    private static func hasPrefix(_ name: String, _ query: String) -> Bool {
        name.range(of: query, options: [.anchored, .caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
    }

    private static func match(_ query: String, in names: [String]) -> Int? {
        if let prefixed = names.firstIndex(where: { hasPrefix($0, query) }) {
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
