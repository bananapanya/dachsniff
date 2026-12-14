import Foundation

/// 선택한 항목들에서 태그 하나가 어떤 상태인지(메뉴의 체크·혼합 표시용).
public enum TagSelectionState: Equatable {
    /// 어느 항목에도 없다.
    case none
    /// 일부 항목에만 있다.
    case mixed
    /// 모든 항목에 있다.
    case all

    /// 이 상태에서 누르면 더할지(false면 뺀다). Finder처럼 모두 가졌을 때만 뺀다.
    public var togglingAdds: Bool { self != .all }
}

/// 여러 항목의 태그를 미리 읽어 둔 값으로 선택 상태를 계산한다. 디스크를 읽지 않는다.
public struct TagSelection: Equatable {
    public let tagsPerItem: [[FinderTag]]

    public init(_ tagsPerItem: [[FinderTag]]) {
        self.tagsPerItem = tagsPerItem
    }

    public var isEmpty: Bool { tagsPerItem.isEmpty }

    public func state(of tag: FinderTag) -> TagSelectionState {
        guard let first = tagsPerItem.first else { return .none }
        let hasTag = first.contains { $0.isSameTag(as: tag) }
        for tags in tagsPerItem.dropFirst() {
            if tags.contains(where: { $0.isSameTag(as: tag) }) != hasTag { return .mixed }
        }
        return hasTag ? .all : .none
    }

    /// 모든 항목이 가진 태그. 첫 항목에 저장된 순서를 따른다.
    public var commonTags: [FinderTag] {
        guard let first = tagsPerItem.first else { return [] }
        return TagCatalog.unique(first).filter { state(of: $0) == .all }
    }

    /// 어느 항목이든 가진 태그. 처음 나온 순서를 따르고 같은 태그는 하나만 남긴다.
    public var allTags: [FinderTag] {
        TagCatalog.unique(tagsPerItem.flatMap { $0 })
    }
}

/// 태그 이름으로 태그를 찾고, 고를 수 있는 태그 목록과 자동 완성을 만든다.
public enum TagCatalog {
    /// 고를 수 있는 태그: 표준 색 태그, 사용자 태그, 선택 항목에만 있는 태그 순.
    public static func available(custom: [FinderTag], inSelection: [FinderTag] = []) -> [FinderTag] {
        unique(StandardTags.all + custom + inSelection)
    }

    /// 이름에 맞는 태그. `known`에서 먼저 찾고(대소문자 무시), 없으면 색 없는 새 태그를 만든다.
    /// 앞뒤 공백은 지운다. 빈 이름이면 nil.
    public static func resolve(_ name: String, known: [FinderTag]) -> FinderTag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n") else { return nil }
        if let exact = known.first(where: { $0.name == trimmed }) { return exact }
        if let folded = known.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) { return folded }
        return FinderTag(name: trimmed)
    }

    /// 입력 중인 글자로 시작하는 태그 이름(대소문자 무시). 이미 붙은 태그는 뺀다.
    public static func completions(for prefix: String, known: [FinderTag], excluding: [FinderTag] = []) -> [String] {
        let trimmed = prefix.trimmingCharacters(in: .whitespaces)
        return known
            .filter { tag in !excluding.contains { $0.isSameTag(as: tag) } }
            .map(\.name)
            .filter { trimmed.isEmpty || $0.range(of: trimmed, options: [.caseInsensitive, .anchored]) != nil }
    }

    /// 같은 태그(`isSameTag`)를 하나만 남긴다. 순서는 처음 나온 순서.
    public static func unique(_ tags: [FinderTag]) -> [FinderTag] {
        var result: [FinderTag] = []
        for tag in tags where !result.contains(where: { $0.isSameTag(as: tag) }) {
            result.append(tag)
        }
        return result
    }

    /// 편집 전후 태그 목록의 차이.
    public static func difference(from old: [FinderTag], to new: [FinderTag]) -> (added: [FinderTag], removed: [FinderTag]) {
        let added = unique(new).filter { tag in !old.contains { $0.isSameTag(as: tag) } }
        let removed = unique(old).filter { tag in !new.contains { $0.isSameTag(as: tag) } }
        return (added, removed)
    }

    /// 목록 행에 그릴 점의 색. 색 있는 태그만, 같은 색은 한 번, 가장 최근(뒤쪽) `limit`개를 저장 순서대로.
    public static func dotColors(for tags: [FinderTag], limit: Int = 3) -> [TagColor] {
        var colors: [TagColor] = []
        for tag in tags.reversed() where tag.color != .none && !colors.contains(tag.color) {
            colors.append(tag.color)
            if colors.count == limit { break }
        }
        return colors.reversed()
    }
}
