import Foundation

/// 인덱스 배열을 포인터로 본 것. 읽기 잠금을 잡은 동안만 유효하다.
struct IndexScanView {
    let flags: UnsafePointer<UInt8>
    let foldOffset: UnsafePointer<UInt32>
    let foldLength: UnsafePointer<UInt16>
    let depth: UnsafePointer<UInt8>
    let charMask: UnsafePointer<UInt32>
    let parent: UnsafePointer<UInt32>
    let size: UnsafePointer<Int64>
    let modified: UnsafePointer<Int64>
    let bytes: UnsafePointer<UInt8>
    let count: Int
}

extension IndexStore {
    func withScanView<T>(_ body: (IndexScanView) throws -> T) rethrows -> T {
        precondition(slotCount > 0, "빈 인덱스는 훑지 않는다")
        return try flags.withUnsafeBufferPointer { flags in
            try foldOffset.withUnsafeBufferPointer { foldOffset in
                try foldLength.withUnsafeBufferPointer { foldLength in
                    try depth.withUnsafeBufferPointer { depth in
                      try charMask.withUnsafeBufferPointer { charMask in
                        try parent.withUnsafeBufferPointer { parent in
                            try size.withUnsafeBufferPointer { size in
                                try modified.withUnsafeBufferPointer { modified in
                                    try bytes.withUnsafeBufferPointer { bytes in
                                        try body(IndexScanView(
                                            flags: flags.baseAddress!,
                                            foldOffset: foldOffset.baseAddress!,
                                            foldLength: foldLength.baseAddress!,
                                            depth: depth.baseAddress!,
                                            charMask: charMask.baseAddress!,
                                            parent: parent.baseAddress!,
                                            size: size.baseAddress!,
                                            modified: modified.baseAddress!,
                                            bytes: bytes.baseAddress!,
                                            count: flags.count
                                        ))
                                    }
                                  }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// 인덱스 전체를 여러 스레드로 나눠 훑는다. 호출자가 읽기 잠금을 잡고 부른다.
enum IndexSearcher {
    static let chunkSize = 32_768

    private struct ChunkResult {
        var count = 0
        var top: TopKeys
        var cancelled = false
    }

    static func search(_ query: SearchQuery, in store: IndexStore, cancellation: SearchCancellation?) throws -> SearchPage {
        let started = DispatchTime.now()
        let compiled = CompiledQuery(query, store: store)
        let offset = max(0, query.offset)
        let limit = max(0, query.limit)
        guard !compiled.scopeMissing, store.slotCount > 0 else { return SearchPage(totalCount: 0, offset: offset, hits: [], elapsed: 0) }

        // 낱말을 한 버퍼에 모아 포인터 하나로 넘긴다.
        var termBytes: [UInt8] = []
        var termRanges: [Range<Int>] = []
        for term in compiled.terms {
            termRanges.append(termBytes.count..<termBytes.count + term.count)
            termBytes.append(contentsOf: term)
        }
        termBytes.append(0)

        let keepCount = limit > Int.max - offset ? Int.max : offset + limit
        let (total, keys) = try store.withScanView { view -> (Int, [RankKey]) in
            let chunkCount = (view.count + chunkSize - 1) / chunkSize
            let top = TopKeys(capacity: keepCount, tieBreak: nameTieBreak(compiled.sort, view))
            var results = [ChunkResult](repeating: ChunkResult(top: top), count: chunkCount)
            termBytes.withUnsafeBufferPointer { terms in
                let scanner = ChunkScanner(
                    view: view, query: compiled, terms: terms.baseAddress!, termRanges: termRanges,
                    cancellation: cancellation
                )
                results.withUnsafeMutableBufferPointer { slots in
                    DispatchQueue.concurrentPerform(iterations: chunkCount) { chunk in
                        let start = chunk * chunkSize
                        let range = start..<min(start + chunkSize, view.count)
                        scanner.scan(range, into: &slots[chunk])
                    }
                }
            }
            if results.contains(where: \.cancelled) || cancellation?.isCancelled == true {
                throw SearchError.cancelled
            }
            // 조각마다 상위 K개를 갖고 있다. 모두 이어 붙여 정렬하면 K가 클 때(폴더 안 검색) 대부분을 헛되이 정렬한다.
            var best = top
            for result in results {
                for key in result.top.keys where key.primary <= best.worstPrimary { best.offer(key) }
            }
            let merged = best.keys.sorted(by: top.precedes)
            return (results.reduce(0) { $0 + $1.count }, merged)
        }

        let pageKeys = keys.dropFirst(offset).prefix(limit)
        let hits = pageKeys.map { makeHit($0, store: store, compiled: compiled) }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1e9
        return SearchPage(totalCount: total, offset: offset, hits: hits, elapsed: elapsed)
    }

    /// 이름순에서 정렬 키에 든 앞 16바이트가 같은 두 이름은 그 뒤를 비교한다.
    private static func nameTieBreak(_ sort: SearchQuery.Sort, _ view: IndexScanView) -> ((UInt32, UInt32) -> Int32)? {
        guard case .name(let ascending) = sort else { return nil }
        let keyed = 16
        return { left, right in
            let leftLength = Int(view.foldLength[Int(left)]), rightLength = Int(view.foldLength[Int(right)])
            let common = min(leftLength, rightLength) - keyed
            var order = common <= 0 ? 0 : memcmp(
                view.bytes + Int(view.foldOffset[Int(left)]) + keyed, view.bytes + Int(view.foldOffset[Int(right)]) + keyed, common
            )
            if order == 0 { order = Int32(leftLength - rightLength) }
            return ascending ? order : -order
        }
    }

    private static func makeHit(_ key: RankKey, store: IndexStore, compiled: CompiledQuery) -> SearchHit {
        let entry = FileIndex.makeEntry(store, key.id)
        let match: SearchHit.Match
        if case .relevance = compiled.sort {
            match = SearchHit.Match(rawValue: Int(key.primary >> 62)) ?? .substring
        } else {
            match = ChunkScanner.matchClass(of: key.id, store: store, compiled: compiled)
        }
        return SearchHit(
            id: entry.id, name: entry.name, path: store.path(of: key.id),
            isDirectory: entry.isDirectory, isSymlink: entry.isSymlink, isHidden: entry.isHidden,
            size: entry.size, modificationDate: entry.modificationDate, match: match
        )
    }

    private struct ChunkScanner {
        let view: IndexScanView
        let query: CompiledQuery
        let terms: UnsafePointer<UInt8>
        let termRanges: [Range<Int>]
        let cancellation: SearchCancellation?

        func scan(_ range: Range<Int>, into result: inout ChunkResult) {
            let skipMask = EntryFlags.root.rawValue | (query.includeHidden ? 0 : EntryFlags.hidden.rawValue)
            let live = EntryFlags.live.rawValue
            let required = query.requiredMask
            let directory = EntryFlags.directory.rawValue
            for index in range {
                if index & 4095 == 0, cancellation?.isCancelled == true {
                    result.cancelled = true
                    return
                }
                let flags = view.flags[index]
                guard flags & live != 0, flags & skipMask == 0 else { continue }
                switch query.kind {
                case .any: break
                case .filesOnly: if flags & directory != 0 { continue }
                case .foldersOnly: if flags & directory == 0 { continue }
                }
                // 낱말의 글자 종류가 이름에 다 있어야 이름 바이트를 본다(대부분 여기서 걸러진다).
                guard view.charMask[index] & required == required else { continue }
                let length = Int(view.foldLength[index])
                let name = view.bytes + Int(view.foldOffset[index])
                guard matchesTerms(name, length), matchesExtension(name, length), isInScope(index) else { continue }
                result.count += 1
                // 일치가 수백만 개일 때(한 글자 검색) 대부분은 상위 K개에 못 든다. 싼 앞부분 키로 먼저 거른다.
                let primary = primaryKey(index, name, length)
                if primary > result.top.worstPrimary { continue }
                result.top.offer(RankKey(primary: primary, secondary: secondaryKey(name, length), id: UInt32(index)))
            }
        }

        @inline(__always)
        private func matchesTerms(_ name: UnsafePointer<UInt8>, _ length: Int) -> Bool {
            for range in termRanges {
                if range.count > length { return false }
                // 한 글자 a–z는 마스크 비트가 그 글자에만 쓰이므로 마스크를 통과했으면 이미 들어 있다.
                if range.count == 1, CharacterMask.isExact(terms[range.lowerBound]) { continue }
                if memmem(name, length, terms + range.lowerBound, range.count) == nil { return false }
            }
            return true
        }

        @inline(__always)
        private func matchesExtension(_ name: UnsafePointer<UInt8>, _ length: Int) -> Bool {
            guard !query.extensions.isEmpty else { return true }
            for ext in query.extensions where ext.count <= length {
                if ext.withUnsafeBufferPointer({ memcmp(name + length - $0.count, $0.baseAddress!, $0.count) }) == 0 {
                    return true
                }
            }
            return false
        }

        @inline(__always)
        private func isInScope(_ index: Int) -> Bool {
            guard let scope = query.scope else { return true }
            var current = view.parent[index]
            while current != IndexStore.none {
                if current == scope { return true }
                current = view.parent[Int(current)]
            }
            return false
        }

        @inline(__always)
        private func primaryKey(_ index: Int, _ name: UnsafePointer<UInt8>, _ length: Int) -> UInt64 {
            switch query.sort {
            case .relevance:
                let match = UInt64(Self.matchClass(name, length, query).rawValue)
                let depth = UInt64(view.depth[index])
                return match << 62 | depth << 54 | UInt64(min(length, 0xFFFF)) << 38
            case .name(let ascending):
                let prefix = RankKey.prefixValue(name, count: length)
                return ascending ? prefix : ~prefix
            case .modificationDate(let ascending):
                return RankKey.ordered(view.modified[index], ascending: ascending)
            case .size(let ascending):
                return RankKey.ordered(view.size[index], ascending: ascending)
            }
        }

        @inline(__always)
        private func secondaryKey(_ name: UnsafePointer<UInt8>, _ length: Int) -> UInt64 {
            switch query.sort {
            case .name(let ascending):
                let rest = RankKey.prefixValue(name, count: length, skip: 8)
                return ascending ? rest : ~rest
            default:
                return RankKey.prefixValue(name, count: length)
            }
        }

        /// 정확히 같음(확장자를 뗀 이름이 같아도 포함) → 앞부분 일치 → 부분 일치.
        static func matchClass(_ name: UnsafePointer<UInt8>, _ length: Int, _ query: CompiledQuery) -> SearchHit.Match {
            guard let lead = query.leadTerm else { return .exact }
            return lead.withUnsafeBufferPointer { term -> SearchHit.Match in
                let termLength = term.count
                guard termLength <= length, name[0] == term[0],
                      memcmp(name, term.baseAddress!, termLength) == 0 else { return .substring }
                if query.terms.count == 1 {
                    if termLength == length { return .exact }
                    if name[termLength] == UInt8(ascii: "."),
                       !UnsafeBufferPointer(start: name + termLength + 1, count: length - termLength - 1)
                           .contains(UInt8(ascii: ".")) {
                        return .exact
                    }
                }
                return .prefix
            }
        }

        static func matchClass(of id: UInt32, store: IndexStore, compiled: CompiledQuery) -> SearchHit.Match {
            let index = Int(id)
            let start = Int(store.foldOffset[index])
            let length = Int(store.foldLength[index])
            return store.bytes.withUnsafeBufferPointer { matchClass($0.baseAddress! + start, length, compiled) }
        }
    }
}
