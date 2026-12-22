import Foundation

/// 같은 폴더를 다시 읽었을 때 무엇이 바뀌었는지("실시간 갱신").
///
/// 항목은 경로 키(`key(for:)`: 표준화한 경로, NFC)로 맞춘다. 키가 같고 속성(크기, 날짜, 종류…)이 다르면 `updated`다.
/// 비어 있으면 보이는 것이 하나도 바뀌지 않았으므로 화면을 다시 그리지 않는다.
public struct ItemListDiff: Equatable {
    public var removedKeys: Set<String> = []
    public var inserted: [FileItem] = []
    public var updated: [FileItem] = []

    public init(removedKeys: Set<String> = [], inserted: [FileItem] = [], updated: [FileItem] = []) {
        self.removedKeys = removedKeys
        self.inserted = inserted
        self.updated = updated
    }

    public var isEmpty: Bool { removedKeys.isEmpty && inserted.isEmpty && updated.isEmpty }

    /// 목록의 구성(어떤 항목이 있는지)이 바뀌었는지. 속성만 바뀌었으면 false.
    public var changesMembership: Bool { !removedKeys.isEmpty || !inserted.isEmpty }

    public static func between(_ old: [FileItem], _ new: [FileItem]) -> ItemListDiff {
        let rest = ListAlignment.unmatched(old, new)
        var oldByKey: [String: FileItem] = [:]
        for index in rest.old { oldByKey[key(for: old[index].url)] = old[index] }

        var diff = ItemListDiff()
        var seen = Set<String>()
        for item in rest.new.map({ new[$0] }) {
            let key = key(for: item.url)
            seen.insert(key)
            if let previous = oldByKey[key] {
                if previous != item { diff.updated.append(item) }
            } else {
                diff.inserted.append(item)
            }
        }
        diff.removedKeys = Set(oldByKey.keys).subtracting(seen)
        return diff
    }

    /// 항목 비교용 키. 끝의 `/`, `.`/`..`, 한글 정규화(NFC/NFD) 차이를 없앤다.
    /// `/private/var`·`/private/tmp`·`/private/etc`는 `/var` 등으로 맞춘다. 폴더 목록은 `/private`가 붙은 URL을 주는데,
    /// 표준화는 그 파일이 있을 때만 `/private`를 떼므로(지워진 항목은 그대로 남는다) 직접 맞춰야 같은 항목이 같은 키를 갖는다.
    ///
    /// 큰 폴더에서는 갱신마다 수만 번 불린다. 표준화는 비싸므로 고칠 것이 있는 경로에만 한다.
    public static func key(for url: URL) -> String {
        let path = url.path
        return normalizedPath(isStandard(path) ? path : url.standardizedFileURL.path)
    }

    /// 절대 경로이고 빈 구성 요소(`//`, 끝의 `/`)와 `.`·`..`이 없는지.
    static func isStandard(_ path: String) -> Bool {
        var path = path
        return path.withUTF8 { bytes in
            guard bytes.first == UInt8(ascii: "/") else { return false }
            var length = 0, dots = 0
            for byte in bytes.dropFirst() {
                if byte == UInt8(ascii: "/") {
                    if length == dots, length <= 2 { return false }
                    length = 0
                    dots = 0
                } else {
                    length += 1
                    if byte == UInt8(ascii: ".") { dots += 1 }
                }
            }
            return length != dots || length > 2
        }
    }

    /// 이미 절대 경로인 항목을 비교할 때는 파일 시스템에 접근하지 않는다.
    static func normalizedPath(_ absolutePath: String) -> String {
        var path = absolutePath
        for alias in ["/private/var", "/private/tmp", "/private/etc"]
        where path == alias || path.hasPrefix(alias + "/") {
            path.removeFirst("/private".count)
            break
        }
        return path.precomposedStringWithCanonicalMapping
    }
}

/// 감시자가 알린 변경을 목록에 반영하는 방법.
public enum ItemListPatch {
    /// 이름이 이보다 많이 바뀌었으면 하나씩 다시 읽지 않고 폴더 전체를 다시 읽는다.
    public static let maxPatchedNames = 64

    public enum Plan: Equatable {
        /// 바뀐 이름만 다시 읽는다.
        case patch(Set<String>)
        /// 폴더 전체를 다시 읽는다(폴더 자체가 바뀜, 이벤트가 합쳐짐, 너무 많이 바뀜).
        case reload
    }

    public static func plan(changedNames: Set<String>, directoryChanged: Bool, limit: Int = maxPatchedNames) -> Plan {
        if directoryChanged || changedNames.isEmpty || changedNames.count > limit { return .reload }
        return .patch(changedNames)
    }

    /// 바뀐 이름(`names`, 디스크에 저장된 형태)의 항목만 `lookup`으로 다시 읽어 고친 목록.
    /// `lookup`이 nil을 돌려주면(지워짐, 숨김 파일을 보지 않는 중) 목록에서 뺀다. 순서는 정렬하는 쪽이 정한다.
    public static func applying(
        _ names: Set<String>, to items: [FileItem], in folder: URL, lookup: (URL) -> FileItem?
    ) -> [FileItem] {
        // 한 폴더의 항목이라 이름만 보면 된다. 글자열 비교는 한글 정규화(NFC/NFD) 차이를 이미 무시한다.
        var result = items.filter { !names.contains($0.name) }
        var added = Set<String>()
        for name in names.sorted() {
            // 폴더인지 알려 주지 않으면 이름마다 디스크를 읽는다.
            let url = folder.appendingPathComponent(name, isDirectory: false)
            let key = ItemListDiff.key(for: url)
            guard !added.contains(key), let item = lookup(url) else { continue }
            added.insert(key)
            result.append(item)
        }
        return result
    }
}

/// 줄 목록이 바뀔 때 행을 지우고 끼워 넣어 맞출 수 있는지(목록을 통째로 다시 그리지 않기 위해).
public enum RowChanges {
    public struct Result: Equatable {
        /// 옛 목록 기준으로 지울 행.
        public let removed: IndexSet
        /// 새 목록 기준으로 끼울 행.
        public let inserted: IndexSet
    }

    /// 두 목록에 같이 있는 키의 순서가 같으면 지울 행과 끼울 행. 순서가 바뀐 키가 있으면 nil(다시 그려야 한다).
    /// 키는 목록 안에서 겹치지 않아야 한다.
    public static func between(old: [String], new: [String]) -> Result? {
        let rest = ListAlignment.unmatched(old, new)
        let left = Set(rest.old.map { old[$0] })
        // 양쪽에 같이 남은 키가 없으면, 두 목록에 같이 있는 키는 모두 순서대로 짝지어졌다.
        if !rest.new.contains(where: { left.contains(new[$0]) }) {
            return Result(removed: IndexSet(rest.old), inserted: IndexSet(rest.new))
        }

        let newSet = Set(new)
        let oldSet = Set(old)
        var removed = IndexSet()
        var keptOld: [String] = []
        for (index, key) in old.enumerated() {
            if newSet.contains(key) { keptOld.append(key) } else { removed.insert(index) }
        }
        var inserted = IndexSet()
        var keptNew: [String] = []
        for (index, key) in new.enumerated() {
            if oldSet.contains(key) { keptNew.append(key) } else { inserted.insert(index) }
        }
        guard keptOld == keptNew else { return nil }
        return Result(removed: removed, inserted: inserted)
    }
}
