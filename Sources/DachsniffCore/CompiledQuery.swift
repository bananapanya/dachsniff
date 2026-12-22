import Foundation

/// 검색 조건을 인덱스와 같은 바이트 형태로 바꿔 둔 것. 잠금 안에서 만든다(범위 폴더 ID를 찾아야 하므로).
struct CompiledQuery {
    /// 접은 낱말. 긴 것부터 비교한다(걸러 내는 힘이 크다).
    let terms: [[UInt8]]
    /// 순위를 매길 때 쓰는 첫 낱말.
    let leadTerm: [UInt8]?
    /// 접은 확장자. 앞에 `.`을 붙여 둔다.
    let extensions: [[UInt8]]
    let kind: SearchQuery.ItemKind
    let includeHidden: Bool
    /// 범위 폴더. `underPath`가 있는데 인덱스에 없으면 `scopeMissing`.
    let scope: IndexStore.ID?
    let scopeMissing: Bool
    let sort: SearchQuery.Sort
    /// 모든 낱말의 글자 종류. 이름의 마스크가 이것을 다 품어야 일치할 수 있다.
    let requiredMask: UInt32

    init(_ query: SearchQuery, store: IndexStore) {
        let words = query.text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{3000}" })
        let folded = words.map { NameFolding.fold(String($0)) }.filter { !$0.isEmpty }
        leadTerm = folded.first
        // 다른 낱말에 포함되는 낱말은 비교할 필요가 없지만, 드문 경우라 중복만 뺀다.
        var seen = Set<[UInt8]>()
        terms = folded.filter { seen.insert($0).inserted }.sorted { $0.count > $1.count }
        extensions = query.extensions
            .map { [UInt8(ascii: ".")] + NameFolding.foldExtension($0) }
            .filter { $0.count > 1 }
        requiredMask = folded.reduce(0) { mask, term in term.withUnsafeBufferPointer { mask | CharacterMask.of($0) } }
        kind = query.kind
        includeHidden = query.includeHidden
        sort = query.sort
        if let underPath = query.underPath {
            scope = store.lookup(path: underPath)
            scopeMissing = scope == nil
        } else {
            scope = nil
            scopeMissing = false
        }
    }
}

/// 정렬 키. 작을수록 앞이다. 마지막은 항목 ID로 순서를 결정적으로 만든다.
struct RankKey: Comparable {
    var primary: UInt64
    var secondary: UInt64
    var id: UInt32

    static func < (lhs: RankKey, rhs: RankKey) -> Bool {
        if lhs.primary != rhs.primary { return lhs.primary < rhs.primary }
        if lhs.secondary != rhs.secondary { return lhs.secondary < rhs.secondary }
        return lhs.id < rhs.id
    }

    /// 부호 있는 값을 순서를 지키는 부호 없는 값으로.
    @inline(__always)
    static func ordered(_ value: Int64, ascending: Bool) -> UInt64 {
        let mapped = UInt64(bitPattern: value) ^ (1 << 63)
        return ascending ? mapped : ~mapped
    }

    /// 바이트 앞 8개를 큰 자리부터 채운 값. 사전순 비교의 근사다.
    @inline(__always)
    static func prefixValue(_ bytes: UnsafePointer<UInt8>, count: Int, skip: Int = 0) -> UInt64 {
        if count - skip >= 8 {
            return UnsafeRawPointer(bytes + skip).loadUnaligned(as: UInt64.self).bigEndian
        }
        var value: UInt64 = 0
        for index in 0..<8 {
            value <<= 8
            let position = skip + index
            if position < count { value |= UInt64(bytes[position]) }
        }
        return value
    }
}

/// 상위 K개만 남기는 최대 힙. 루트가 지금까지 남긴 것 중 가장 나쁜 키다.
struct TopKeys {
    let capacity: Int
    private(set) var keys: [RankKey] = []
    /// 가득 찼을 때 남긴 것 중 가장 나쁜 키의 앞부분. 이보다 큰 앞부분을 가진 키는 넣어도 버려진다.
    /// 가득 차기 전에는 최댓값이다.
    private(set) var worstPrimary: UInt64 = .max

    /// 정렬 키가 같은 두 항목(ID)의 순서. 키에 이름 앞부분만 드는 이름순에서 나머지를 비교한다. nil이면 ID 순.
    private let tieBreak: ((UInt32, UInt32) -> Int32)?

    init(capacity: Int, tieBreak: ((UInt32, UInt32) -> Int32)?) {
        self.capacity = capacity
        self.tieBreak = tieBreak
        keys.reserveCapacity(min(capacity, 4096))
    }

    @inline(__always)
    func precedes(_ lhs: RankKey, _ rhs: RankKey) -> Bool {
        if let tieBreak, lhs.primary == rhs.primary, lhs.secondary == rhs.secondary {
            let order = tieBreak(lhs.id, rhs.id)
            if order != 0 { return order < 0 }
        }
        return lhs < rhs
    }

    @inline(__always)
    mutating func offer(_ key: RankKey) {
        guard capacity > 0 else { return }
        if keys.count < capacity {
            keys.append(key)
            siftUp(keys.count - 1)
        } else if precedes(key, keys[0]) {
            keys[0] = key
            siftDown(0)
        } else {
            return
        }
        if keys.count >= capacity { worstPrimary = keys[0].primary }
    }

    private mutating func siftUp(_ start: Int) {
        var child = start
        while child > 0 {
            let parent = (child - 1) / 2
            guard precedes(keys[parent], keys[child]) else { return }
            keys.swapAt(parent, child)
            child = parent
        }
    }

    private mutating func siftDown(_ start: Int) {
        var parent = start
        while true {
            let left = parent * 2 + 1
            guard left < keys.count else { return }
            var largest = left
            if left + 1 < keys.count && precedes(keys[largest], keys[left + 1]) { largest = left + 1 }
            guard precedes(keys[parent], keys[largest]) else { return }
            keys.swapAt(parent, largest)
            parent = largest
        }
    }
}
