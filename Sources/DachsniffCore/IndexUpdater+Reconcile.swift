import Foundation

// MARK: - 폴더 다시 읽기

extension IndexUpdater {
    /// 경로가 루트이거나 루트를 품거나, 그 아래 인덱스 항목이 `largeRescanEntryCount`보다 많은지.
    /// 떼어 낼 수 있는 루트는 따지지 않는다(그 루트는 엔진이 따로 다시 색인한다).
    func isLargeRescan(_ path: String) -> Bool {
        let roots = index.rootPaths.filter { !detachableRoots.contains($0) }
        if roots.contains(where: { CanonicalPath.isSameOrDescendant($0, of: path) }) { return true }
        let limit = largeRescanEntryCount
        return index.read { store in
            guard let id = store.lookup(path: path) else { return false }
            var count = 0
            var stack: [IndexStore.ID] = [id]
            while let current = stack.popLast() {
                var child = store.firstChild[Int(current)]
                while child != IndexStore.none {
                    count += 1
                    if count > limit { return true }
                    stack.append(child)
                    child = store.nextSibling[Int(child)]
                }
            }
            return false
        }
    }

    /// MustScanSubDirs: 경로 아래 전체를 디스크와 맞춘다. 경로가 루트보다 위면 그 아래 루트들을 맞춘다.
    /// `skipping`의 루트는 건드리지 않는다(엔진이 따로 다시 색인한다).
    func rescan(_ path: String, skipping: Set<String> = [], outcome: inout Outcome) {
        let roots = index.rootPaths
        if roots.contains(where: { CanonicalPath.isSameOrDescendant(path, of: $0) }) {
            reconcile(path, recursive: true, outcome: &outcome)
            return
        }
        for root in roots where CanonicalPath.isSameOrDescendant(root, of: path) && !skipping.contains(root) {
            reconcile(root, recursive: true, outcome: &outcome)
        }
    }

    /// 폴더의 바로 아래 항목을 디스크와 비교해 넣고, 고치고, 지운다. `recursive`면 원래 있던 하위 폴더도 같은 식으로 맞춘다.
    /// 새로 생긴 하위 폴더는 통째로 색인한다.
    func reconcile(_ path: String, recursive: Bool, outcome: inout Outcome) {
        let startEventID = FileEventStream.currentEventID
        var pending: [(String, IndexStore.ID?)] = [(path, nil)]
        while let (directory, knownID) = pending.popLast() {
            if builder.isCancelled {
                wasInterrupted = true
                return
            }
            outcome.rescannedDirectories += 1
            guard let id = knownID ?? index.lookup(path: directory) else {
                // 인덱스에 없는 폴더: 새로 생겼거나 제외된 곳이다. 항목 하나로 다룬다.
                upsert(directory, outcome: &outcome)
                continue
            }
            var listing: DirectoryListing
            guard let scanned = diskListing(directory) else { continue }
            switch scanned {
            case .success(let result):
                listing = result
                if knownID == nil { lastListing = (directory, startEventID) }
            case .failure(.notFound):
                upsert(directory, outcome: &outcome)
                continue
            case .failure:
                // 권한 없음 등: 아는 내용을 그대로 둔다.
                continue
            }
            let childPaths = builder.filterExcluded(&listing, parentPath: directory)
            // 바로 아래 폴더의 속성과 ID는 부모 목록에서 이미 읽었다. 시작 폴더만 따로 확인한다.
            var attributes: DiskAttributes?
            if knownID == nil, case .present(let found) = diskState(directory) { attributes = found }
            let result = apply(listing, childPaths: childPaths, to: directory, id: id,
                               attributes: attributes, collectExisting: recursive)
            outcome.appliedPaths += result.changed
            if !result.newDirectories.isEmpty { indexContents(of: result.newDirectories) }
            pending.append(contentsOf: result.existingDirectories)
        }
    }

    /// 인덱스에 막 넣은 폴더들의 아래를 통째로 색인한다.
    func indexContents(of directories: [(IndexStore.ID, String)]) {
        if builder.indexContents(of: directories, onProgress: nil).cancelled { wasInterrupted = true }
    }

    private struct ReconcileResult {
        var changed = 0
        var newDirectories: [(IndexStore.ID, String)] = []
        var existingDirectories: [(String, IndexStore.ID?)] = []
    }

    private func apply(
        _ listing: DirectoryListing,
        childPaths: [String?],
        to directory: String,
        id directoryID: IndexStore.ID,
        attributes: DiskAttributes?,
        collectExisting: Bool
    ) -> ReconcileResult {
        index.writeIfChanged { store, changed in
            var result = ReconcileResult()
            // 디스크를 읽는 사이 ID가 재사용됐으면 그 칸을 덮어쓰지 않는다.
            guard store.isLive(directoryID), store.path(of: directoryID) == directory else { return result }
            if let attributes, attributes.kind.contains(.directory) {
                changed = store.setAttributes(directoryID, attributes)
            }
            // 처음 넣은 순서 그대로라면 이름 복사와 사전 생성을 건너뛴다.
            let ordered = store.hasSameNames(listing, under: directoryID)
            var child = store.firstChild[Int(directoryID)]
            var existing = ordered ? [:] : store.childrenByName(of: directoryID)
            var additions = DirectoryListing()
            additions.bytes = listing.bytes
            var additionPaths: [String?] = []
            for offset in listing.items.indices {
                let position = ordered ? listing.items.count - 1 - offset : offset
                let item = listing.items[position]
                let matched: IndexStore.ID?
                if ordered {
                    matched = child
                    child = store.nextSibling[Int(child)]
                } else {
                    matched = existing.removeValue(forKey: Array(listing.bytes[item.nameRange]))
                }
                if let id = matched {
                    let wasDirectory = store.entryFlags(id).contains(.directory)
                    if wasDirectory == item.isDirectory {
                        if store.setAttributes(
                            id, kind: item.kind, size: item.size, allocated: item.allocated, modified: item.modified
                        ) { result.changed += 1 }
                        if collectExisting, item.isDirectory, !item.isMountPoint || builder.crossesVolumes,
                           let path = childPaths[position] {
                            result.existingDirectories.append((path, id))
                        }
                        continue
                    }
                    store.removeSubtree(id)
                }
                additions.items.append(item)
                additionPaths.append(childPaths[position])
            }
            store.removeChildren(Set(existing.values), of: directoryID)
            result.changed += existing.count + additions.items.count
            if result.changed > 0 { changed = true }
            guard !additions.items.isEmpty else { return result }
            let ids = store.insert(additions, parent: directoryID)
            for (position, item) in additions.items.enumerated() where item.isDirectory {
                guard !item.isMountPoint || builder.crossesVolumes, let path = additionPaths[position] else { continue }
                result.newDirectories.append((ids[position], path))
            }
            return result
        }
    }
}

private extension IndexStore {
    /// 새 항목은 첫 자식으로 연결되므로, 삽입 순서의 역순으로 비교한다.
    func hasSameNames(_ listing: DirectoryListing, under directory: ID) -> Bool {
        var child = firstChild[Int(directory)]
        for item in listing.items.reversed() {
            guard child != Self.none, nameBytes(child).elementsEqual(listing.bytes[item.nameRange]) else { return false }
            child = nextSibling[Int(child)]
        }
        return child == Self.none
    }
}
