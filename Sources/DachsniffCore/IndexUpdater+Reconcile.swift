import Foundation

// MARK: - 폴더 다시 읽기

extension IndexUpdater {
    /// MustScanSubDirs: 경로 아래 전체를 디스크와 맞춘다. 경로가 루트보다 위면 그 아래 루트들을 맞춘다.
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
        var pending: [String] = [path]
        while let directory = pending.popLast() {
            // 열기를 기다리는 폴더는 건드리지 않는다. 열리면 빌더가 마저 채운다.
            if blockedDirectories.covers(directory) { continue }
            outcome.rescannedDirectories += 1
            guard index.lookup(path: directory) != nil else {
                // 인덱스에 없는 폴더: 새로 생겼거나 제외된 곳이다. 항목 하나로 다룬다.
                upsert(directory, outcome: &outcome)
                continue
            }
            var listing: DirectoryListing
            guard let scanned = diskListing(directory) else { continue }
            switch scanned {
            case .success(let result):
                listing = result
            case .failure(.notFound):
                upsert(directory, outcome: &outcome)
                continue
            case .failure:
                // 권한 없음 등: 아는 내용을 그대로 둔다.
                continue
            }
            let childPaths = builder.filterExcluded(&listing, parentPath: directory)
            let result = apply(listing, childPaths: childPaths, to: directory, collectExisting: recursive)
            outcome.appliedPaths += result.changed
            if !result.newDirectories.isEmpty {
                builder.indexContents(of: result.newDirectories, onProgress: nil)
            }
            pending.append(contentsOf: result.existingDirectories)
        }
    }

    private struct ReconcileResult {
        var changed = 0
        var newDirectories: [(IndexStore.ID, String)] = []
        var existingDirectories: [String] = []
    }

    private func apply(
        _ listing: DirectoryListing,
        childPaths: [String?],
        to directory: String,
        collectExisting: Bool
    ) -> ReconcileResult {
        var attributes: DiskAttributes?
        if case .present(let found) = diskState(directory) { attributes = found }
        return index.write { store in
            var result = ReconcileResult()
            guard let directoryID = store.lookup(path: directory) else { return result }
            if let attributes {
                store.setAttributes(
                    directoryID, kind: store.entryFlags(directoryID).union(attributes.kind.intersection(.selfHidden)),
                    size: 0, allocated: 0, modified: attributes.modified
                )
            }
            var existing = store.childrenByName(of: directoryID)
            var additions = DirectoryListing()
            additions.bytes = listing.bytes
            var additionPaths: [String?] = []
            for (position, item) in listing.items.enumerated() {
                if let id = existing.removeValue(forKey: Array(listing.bytes[item.nameRange])) {
                    let wasDirectory = store.entryFlags(id).contains(.directory)
                    if wasDirectory == item.isDirectory {
                        let index = Int(id)
                        if store.size[index] != item.size || store.allocated[index] != item.allocated
                            || store.modified[index] != item.modified {
                            result.changed += 1
                        }
                        store.setAttributes(
                            id, kind: item.kind, size: item.size, allocated: item.allocated, modified: item.modified
                        )
                        if collectExisting, item.isDirectory, !item.isMountPoint || builder.crossesVolumes,
                           let path = childPaths[position] {
                            result.existingDirectories.append(path)
                        }
                        continue
                    }
                    store.removeSubtree(id)
                }
                additions.items.append(item)
                additionPaths.append(childPaths[position])
            }
            for id in existing.values {
                store.removeSubtree(id)
            }
            result.changed += existing.count + additions.items.count
            let ids = store.insert(additions, parent: directoryID)
            for (position, item) in additions.items.enumerated() where item.isDirectory {
                guard !item.isMountPoint || builder.crossesVolumes, let path = additionPaths[position] else { continue }
                result.newDirectories.append((ids[position], path))
            }
            return result
        }
    }
}
