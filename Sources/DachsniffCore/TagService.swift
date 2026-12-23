import Foundation

/// 여러 항목에 태그를 한꺼번에 바꾼 결과.
public struct TagBatchResult {
    public var succeeded: [URL] = []
    public var failed: [(url: URL, error: FileAttributeError)] = []

    public var isComplete: Bool { failed.isEmpty }
}

/// 항목의 Finder 태그를 읽고 쓴다.
///
/// 태그는 `com.apple.metadata:_kMDItemUserTags` xattr(문자열 배열)에 저장된다.
/// `URLResourceKey.tagNamesKey`는 색을 돌려주지 않으므로 xattr를 직접 읽고 쓴다.
/// 시스템은 마지막 색 태그의 색을 예전 색 레이블(`FinderLabel`)에도 남기므로 같이 맞춘다.
/// 디스크를 건드리므로 백그라운드에서 부른다.
public struct TagService {
    public init() {}

    // MARK: - 읽기

    /// 항목의 태그(저장된 순서). 태그가 없거나 읽을 수 없으면 빈 배열.
    public func tags(of url: URL) -> [FinderTag] {
        (try? storedTags(of: url)) ?? []
    }

    /// 태그를 읽지 못했거나 모르는 형식이면 오류를 던진다. 빈 목록으로 보고 고쳐 쓰면 있던 태그가 지워진다.
    private func storedTags(of url: URL) throws -> [FinderTag] {
        guard let data = try ExtendedAttributes.value(ExtendedAttributes.userTags, at: url), !data.isEmpty else {
            // 색 레이블만 있는 항목은 시스템도 그 색의 태그가 있는 것으로 본다.
            return FinderLabel.color(of: url).flatMap(StandardTags.tag(for:)).map { [$0] } ?? []
        }
        guard let stored = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return stored.map(FinderTag.init(storageString:)).filter { !$0.name.isEmpty }
    }

    // MARK: - 쓰기

    /// 태그 전체를 바꾼다. 같은 태그가 겹치면 처음 것만 남기고, 빈 배열이면 태그 속성을 지운다.
    public func setTags(_ tags: [FinderTag], of url: URL) throws {
        var unique: [FinderTag] = []
        for tag in tags where !tag.name.isEmpty && !unique.contains(where: { $0.isSameTag(as: tag) }) {
            unique.append(tag)
        }
        do {
            if unique.isEmpty {
                try ExtendedAttributes.remove(ExtendedAttributes.userTags, at: url)
            } else {
                try ExtendedAttributes.writePropertyList(
                    unique.map(\.storageString), name: ExtendedAttributes.userTags, at: url)
            }
            try FinderLabel.setColor(unique.last { $0.color != .none }?.color ?? .none, of: url)
        } catch {
            throw FileAttributeError.make(error, action: "태그를 변경하지", url: url)
        }
    }

    /// 태그를 더한다. 같은 태그가 이미 있으면 새 색으로 바꾸고 자리는 유지한다.
    public func addTag(_ tag: FinderTag, to url: URL) throws {
        var current = try tagsToEdit(of: url)
        if let index = current.firstIndex(where: { $0.isSameTag(as: tag) }) {
            guard current[index] != tag else { return }
            current[index] = tag
        } else {
            current.append(tag)
        }
        try setTags(current, of: url)
    }

    public func removeTag(_ tag: FinderTag, from url: URL) throws {
        let current = try tagsToEdit(of: url)
        let remaining = current.filter { !$0.isSameTag(as: tag) }
        guard remaining.count != current.count else { return }
        try setTags(remaining, of: url)
    }

    private func tagsToEdit(of url: URL) throws -> [FinderTag] {
        do {
            return try storedTags(of: url)
        } catch {
            throw FileAttributeError.make(error, action: "태그를 변경하지", url: url)
        }
    }

    // MARK: - 여러 항목

    public func addTag(_ tag: FinderTag, to urls: [URL]) -> TagBatchResult {
        apply(to: urls) { try addTag(tag, to: $0) }
    }

    public func removeTag(_ tag: FinderTag, from urls: [URL]) -> TagBatchResult {
        apply(to: urls) { try removeTag(tag, from: $0) }
    }

    /// 선택한 항목 전체가 이 태그를 갖고 있는지(메뉴의 체크 표시용).
    /// 일부만 가졌으면 `nil`을 돌려줘 혼합 상태로 그릴 수 있다.
    public func hasTag(_ tag: FinderTag, in urls: [URL]) -> Bool? {
        guard !urls.isEmpty else { return false }
        let count = urls.filter { tags(of: $0).contains { $0.isSameTag(as: tag) } }.count
        if count == urls.count { return true }
        return count == 0 ? false : nil
    }

    private func apply(to urls: [URL], _ operation: (URL) throws -> Void) -> TagBatchResult {
        var result = TagBatchResult()
        for url in urls {
            do {
                try operation(url)
                result.succeeded.append(url)
            } catch let error as FileAttributeError {
                result.failed.append((url, error))
            } catch {
                result.failed.append((url, FileAttributeError.make(error, action: "태그를 변경하지", url: url)))
            }
        }
        return result
    }
}
