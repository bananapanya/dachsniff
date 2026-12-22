import Foundation

// MARK: - 색인에서 모으기

extension FolderSizeSample {
    /// `roots`(실제 경로) 아래에서 `minimumSize` 이상이고 `maximumDepth`단계 안인 폴더와 그 크기. 루트는 작아도 담는다.
    ///
    /// 자식 목록을 따라 내려가면 큰 폴더의 파일을 모두 짚어야 해서, 배열을 한 번 훑어 큰 폴더만 고른 뒤 이름을 읽는다.
    /// 상위 폴더의 합은 하위 폴더보다 작을 수 없으므로 고른 폴더의 상위 폴더는 모두 함께 골라진다.
    static func folders(
        in index: FileIndex, roots: [String],
        minimumSize: Int64 = FolderSizeSample.minimumSize, maximumDepth: Int = FolderSizeSample.maximumDepth
    ) -> [(path: String, size: Int64)] {
        index.read { store in
            var paths: [IndexStore.ID: String] = [:]
            var result: [(path: String, size: Int64)] = []
            // 부모의 경로를 먼저 알아야 이어 붙일 수 있다.
            for id in largeFolders(in: store, minimumSize, maximumDepth).sorted(by: { store.depth[Int($0)] < store.depth[Int($1)] }) {
                let name = store.name(of: id)
                let path: String
                if store.entryFlags(id).contains(.root) {
                    guard roots.contains(name) else { continue }
                    path = name
                } else if let parent = paths[store.parent[Int(id)]] {
                    path = parent == "/" ? "/" + name : parent + "/" + name
                } else {
                    continue
                }
                paths[id] = path
                result.append((path, store.subtreeAllocated[Int(id)]))
            }
            return result
        }
    }

    private static func largeFolders(in store: IndexStore, _ minimumSize: Int64, _ maximumDepth: Int) -> [IndexStore.ID] {
        let folder = EntryFlags([.live, .directory]).rawValue
        var found: [IndexStore.ID] = store.roots.filter { store.subtreeAllocated[Int($0)] < minimumSize }
        store.flags.withUnsafeBufferPointer { flags in
            store.subtreeAllocated.withUnsafeBufferPointer { totals in
                store.depth.withUnsafeBufferPointer { depth in
                    for slot in 0..<flags.count
                    where totals[slot] >= minimumSize && flags[slot] & folder == folder && Int(depth[slot]) <= maximumDepth {
                        found.append(IndexStore.ID(slot))
                    }
                }
            }
        }
        return found
    }
}

extension QuickSearchEngine.Configuration {
    /// 무엇을 색인하는지(기본 루트와 제외 규칙)의 짧은 지문. 앱을 다시 켜도 같다. 파일 이름에 써도 되는 글자뿐이다.
    public var coverage: String {
        // FNV-1a. `Hasher`는 실행할 때마다 값이 다르다.
        let hash = tag.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
        return String(hash, radix: 16)
    }
}

extension QuickSearchEngine {
    /// 지금 색인의 폴더 크기. 색인이 아직 디스크와 맞춰지지 않았으면 nil이고, 맞춰지면 상태가 바뀌었다고 알리므로 그때 다시 부른다.
    ///
    /// 전체를 훑은 지 오래됐거나 놓친 변경이 있으면 먼저 다시 훑는다(그동안 nil). 잠깐씩만 켜는 엔진은 정기 점검까지 가지 못해서
    /// 여기서 하지 않으면 어긋난 것이 계속 쌓인다. 방금 훑었으면 변경을 또 놓쳤더라도 그대로 쓴다(바쁜 디스크에서 되풀이하지 않게).
    ///
    /// 작업 큐에서 하던 일이 끝나기를 기다리고 디스크의 남은 공간을 물으므로 백그라운드에서 부른다.
    public func folderSizeSample() -> FolderSizeSample? {
        guard status.state == .ready else { return nil }
        return workQueue.sync {
            let status = self.status
            // 지난번에 읽지 못한 폴더를 다시 읽는 동안에는 그 폴더가 비어 보인다.
            guard status.state == .ready, !isStopping, retryBuilder == nil else { return nil }
            let age = lastFullScan.map { Date().timeIntervalSince($0) } ?? .infinity
            if age > (pendingFullScan == nil ? Self.fullScanInterval : fullScanSpacing) {
                workQueue.async { self.rebuild() }
                return nil
            }
            let folders = FolderSizeSample.folders(in: index, roots: roots)
            guard !folders.isEmpty else { return nil }
            let volume = try? URL(fileURLWithPath: "/", isDirectory: true)
                .resourceValues(forKeys: URLResourceValues.availableCapacityKeys)
            return FolderSizeSample(
                date: Date(), coverage: configuration.coverage,
                unreadable: Set(status.deniedPaths).union(blocked.all).sorted(),
                availableBytes: volume?.availableCapacity, folders: folders)
        }
    }
}
