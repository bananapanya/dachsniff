import Foundation

// MARK: - 이름 변경

extension IndexUpdater {
    /// 같은 inode의 이름 변경 두 건(옛 경로는 없고 새 경로는 있음)을 인덱스 안의 이동으로 바꾼다. 아래 항목은 그대로 따라간다.
    /// 옮긴 폴더는 아래 전체를 다시 읽어 맞춘다. 옮기기 직전에 그 안에서 바뀐 것은 이제 없는 옛 경로로 와서 반영할 수 없다.
    func applyRenames(_ changes: inout [String: FileEvent], outcome: inout Outcome) {
        var byInode: [UInt64: [String]] = [:]
        for (path, event) in changes where event.flags.contains(.renamed) {
            if let inode = event.inode { byInode[inode, default: []].append(path) }
        }
        for paths in byInode.values where paths.count == 2 {
            let states = paths.map(diskState)
            let present = zip(paths, states).compactMap { path, state -> (String, DiskAttributes)? in
                if case .present(let attributes) = state, !isStoredInAnotherCase(path) { return (path, attributes) }
                return nil
            }
            // 막힌 경로가 끼면 짝짓지 않는다(항목별 처리에서 건너뛴다).
            guard !states.contains(.blocked), present.count == 1, let (newPath, attributes) = present.first,
                  let oldPath = paths.first(where: { $0 != newPath }),
                  let newParentPath = CanonicalPath.parent(of: newPath) else { continue }
            if attributes.kind.contains(.directory), exclusions.excludesDirectory(path: newPath) { continue }
            let newName = Array(CanonicalPath.lastComponent(of: newPath).utf8)
            let moved: Bool = index.writeIfChanged { store, changed in
                guard let id = store.lookup(path: oldPath), !store.entryFlags(id).contains(.root),
                      store.lookup(path: newPath) == nil,
                      let newParent = store.lookup(path: newParentPath),
                      store.entryFlags(id).contains(.directory) == attributes.kind.contains(.directory) else {
                    return false
                }
                newName.withUnsafeBufferPointer { store.move(id, to: newParent, name: $0) }
                store.setAttributes(id, attributes)
                changed = true
                return true
            }
            guard moved else { continue }
            changes[oldPath] = nil
            changes[newPath] = nil
            outcome.appliedPaths += 2
            if attributes.kind.contains(.directory) {
                reconcile(newPath, recursive: true, outcome: &outcome)
            }
        }
    }
}

// MARK: - 항목별 반영

extension IndexUpdater {
    func applyItemChanges(_ changes: [String: FileEvent], outcome: inout Outcome) {
        // 한 폴더에 몰린 변경은 폴더를 한 번 다시 읽는 편이 싸다.
        var byParent: [String: (count: Int, latest: UInt64)] = [:]
        for (path, event) in changes {
            guard let parent = CanonicalPath.parent(of: path) else { continue }
            let known = byParent[parent] ?? (0, 0)
            byParent[parent] = (known.count + 1, max(known.latest, event.id))
        }
        let busyParents = byParent.filter { isWorthRescanning($0.key, changes: $0.value.count) }
        // 부모가 먼저 생기도록 얕은 경로부터.
        let ordered = changes.sorted { depth(of: $0.key) < depth(of: $1.key) }
        for (path, event) in ordered {
            // 폴더를 한 번 다시 읽어도 통째로 들어온 하위 폴더의 안쪽은 맞지 않으므로, 그런 폴더는 따로 맞춘다.
            if let parent = CanonicalPath.parent(of: path), busyParents[parent] != nil,
               !Self.mayReplaceFolder(event.flags) { continue }
            upsert(path, flags: event.flags, outcome: &outcome)
        }
        for (parent, changed) in busyParents.sorted(by: { depth(of: $0.key) < depth(of: $1.key) }) {
            // 폴더 하나에서 수만 개가 바뀌면 이벤트가 수십 개씩 나뉘어 잇달아 온다. 앞 묶음에서 읽은 목록에 이미 들었으면 다시 읽지 않는다.
            if let lastListing, lastListing.path == parent, changed.latest <= lastListing.eventID { continue }
            reconcile(parent, recursive: false, outcome: &outcome)
        }
    }

    /// 폴더를 한 번 다시 읽는 편이 항목별로 맞추는 것보다 싼지. 다시 읽는 비용은 폴더 크기에 비례하므로 큰 폴더일수록
    /// 더 많이 바뀌어야 한다(실측: 10만 개 폴더를 다시 읽으면 80~360ms, 40개만 맞추면 10ms). 항목을 찾는 비용도 폴더 크기에
    /// 비례하므로 `largeDirectoryRescanThreshold`를 넘으면 아무리 큰 폴더라도 다시 읽는다.
    private func isWorthRescanning(_ directory: String, changes: Int) -> Bool {
        guard changes >= directoryRescanThreshold else { return false }
        guard changes < largeDirectoryRescanThreshold else { return true }
        let enough = changes * Self.childrenPerChange
        return index.read { store in
            guard let id = store.lookup(path: directory) else { return true }
            var count = 0
            var child = store.firstChild[Int(id)]
            while child != IndexStore.none {
                count += 1
                if count > enough { return false }
                child = store.nextSibling[Int(child)]
            }
            return true
        }
    }

    /// 다시 읽으려면 항목 이만큼마다 하나는 바뀌어야 한다.
    private static let childrenPerChange = 50

    /// 다른 폴더가 그 이름 자리에 통째로 들어왔을 수 있는지(이름 변경, 복제). 안쪽 항목의 이벤트는 따로 오지 않는다.
    private static func mayReplaceFolder(_ flags: FileEventFlags) -> Bool {
        flags.contains(.isDirectory) && !flags.isDisjoint(with: [.renamed, .cloned])
    }

    /// 경로 하나를 디스크 상태에 맞춘다. 있으면 넣거나 고치고, 없으면 지운다.
    func upsert(_ path: String, flags: FileEventFlags = [], outcome: inout Outcome) {
        let attributes: DiskAttributes
        switch diskState(path) {
        case .blocked:
            // 열 수 없는 동안은 모른다. 지우지 않는다(열리면 그 폴더를 다시 읽는다).
            return
        case .present(let found):
            // 대소문자만 바뀌어 이제 없는 이름이다. 인덱스에 없더라도 폴더를 다시 읽어 목록에 있는 이름을 따른다.
            if !flags.isDisjoint(with: [.renamed, .removed]), let parent = CanonicalPath.parent(of: path),
               isStoredInAnotherCase(path) {
                reconcile(parent, recursive: false, outcome: &outcome)
                return
            }
            attributes = found
        case .missing:
            outcome.appliedPaths += 1
            index.writeIfChanged { store, changed in
                guard let id = store.lookup(path: path) else { return }
                if store.entryFlags(id).contains(.root) {
                    if detachableRoots.contains(path) {
                        if !outcome.lostRoots.contains(path) { outcome.lostRoots.append(path) }
                    } else {
                        outcome.needsRebuild = true
                    }
                } else {
                    store.removeSubtree(id)
                    changed = true
                }
            }
            return
        }
        outcome.appliedPaths += 1
        let isDirectory = attributes.kind.contains(.directory)
        if isDirectory, exclusions.excludesDirectory(path: path) { return }
        guard let parentPath = CanonicalPath.parent(of: path) else { return }
        var existed = false
        let newDirectory: IndexStore.ID? = index.writeIfChanged { store, changed in
            if let id = store.lookup(path: path) {
                if store.entryFlags(id).contains(.directory) == isDirectory {
                    existed = true
                    changed = store.setAttributes(id, attributes)
                    return nil
                }
                store.removeSubtree(id)
                changed = true
            }
            var listing = DirectoryListing()
            listing.append(
                name: CanonicalPath.lastComponent(of: path), kind: attributes.kind,
                size: attributes.size, allocated: attributes.allocated, modified: attributes.modified
            )
            guard let parent = store.lookup(path: parentPath), store.entryFlags(parent).contains(.directory),
                  let id = store.insert(listing, parent: parent).first else { return nil }
            changed = true
            return isDirectory ? id : nil
        }
        if let newDirectory {
            indexContents(of: [(newDirectory, path)])
        } else if existed, Self.mayReplaceFolder(flags) {
            reconcile(path, recursive: true, outcome: &outcome)
        }
    }
}
