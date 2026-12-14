import Foundation

/// FSEvents 묶음을 인덱스에 반영한다. 플래그는 힌트로만 쓰고, 경로마다 디스크의 현재 상태를 읽어 맞춘다
/// (FSEvents는 같은 경로의 이벤트를 합치므로 "생성+삭제"처럼 순서를 알 수 없는 플래그가 온다).
///
/// 스레드 안전하지 않다. 한 직렬 큐에서만 부른다. 인덱스 자체는 이 동안에도 검색할 수 있다.
public final class IndexUpdater {
    public struct Outcome: Equatable {
        /// 반영한 항목 경로 수.
        public var appliedPaths = 0
        /// 다시 읽은 폴더 수(MustScanSubDirs, 한 폴더에 몰린 변경).
        public var rescannedDirectories = 0
        /// 이 묶음에 과거 이벤트 재생 끝 표시가 있었다.
        public var historyDone = false
        /// 루트가 옮겨지거나 지워져 전체를 다시 색인해야 한다.
        public var needsRebuild = false
        /// 볼륨이 마운트되거나 해제됐다.
        public var volumesChanged = false
        /// `needsRebuild`의 까닭이 큰 범위의 다시 훑기(MustScanSubDirs)다. 루트가 바뀐 것이 아니다.
        public var rebuildForLargeRescan = false
        /// 사라진(해제되거나 지워진) 떼어 낼 수 있는 루트(`detachableRoots`). 전체를 다시 색인하지 않고 그 루트만 뺀다.
        public var lostRoots: [String] = []
        /// 통째로 다시 훑어야 하는 떼어 낼 수 있는 루트(그 루트나 큰 하위 트리의 다시 훑기, 루트 자리가 바뀜).
        /// 작업 큐를 막지 않도록 엔진이 그 루트만 따로 다시 색인한다.
        public var rootsToRescan: [String] = []

        public init() {}
    }

    public let index: FileIndex
    public let exclusions: IndexExclusions
    /// 마지막으로 반영한 이벤트 ID. 스냅샷에 같이 저장한다.
    public private(set) var lastEventID: UInt64
    /// 큰 범위의 다시 훑기를 다시 색인으로 바꿔도 되는지. 연달아 다시 색인하지 않도록 엔진이 끈다.
    public var allowsRebuildForLargeRescans = true
    /// 이 ID까지의 이벤트는 전체 색인이 디스크를 직접 읽으며 이미 반영했다. 색인 직후 기록을 재생할 때
    /// FSEvents가 그 구간을 `/` 다시 훑기로 합쳐 보내는 일이 잦다(실측). 그 구간의 큰 다시 훑기는 건너뛴다.
    public var coveredThroughEventID: UInt64 = 0
    /// 다시 훑을 하위 트리의 항목이 이보다 많으면 큰 범위로 본다.
    public var largeRescanEntryCount = 100_000
    /// 한 폴더에 이만큼 이상 변경이 몰리면 항목별로 처리하지 않고 폴더를 한 번 다시 읽는다.
    public var directoryRescanThreshold = 32
    /// 기본 루트와 따로 붙였다 뗐다 하는 루트(외장·네트워크 볼륨). 이 루트가 사라지거나 크게 바뀌어도 전체를
    /// 다시 색인하지 않고 `Outcome.lostRoots`·`rootsToRescan`으로 알린다. 실제 경로로 준다.
    var detachableRoots: Set<String> = []
    let builder: IndexBuilder
    /// 디스크 호출을 시간 제한을 두고 한다. 개인정보 보호 동의를 기다리며 멈추는 경로 때문에 갱신 큐가 멈추지 않게 한다.
    let disk: GuardedDiskAccess
    /// 멈췄던 경로가 마침내 열렸다(그 폴더를 다시 읽어야 한다). 아무 스레드에서나 불린다.
    var onUnblocked: ((String) -> Void)?

    /// 읽기가 멈춰 있는 폴더. 그 아래 경로는 건드리지 않는다(건드리면 갱신 큐가 멈춘다). 빌더와 같이 쓴다.
    var blockedDirectories: BlockedDirectorySet {
        get { builder.blockedDirectories }
        set { builder.blockedDirectories = newValue }
    }

    public convenience init(
        index: FileIndex,
        exclusions: IndexExclusions = .default,
        crossesVolumes: Bool = false,
        lastEventID: UInt64 = 0
    ) {
        self.init(
            index: index, exclusions: exclusions, crossesVolumes: crossesVolumes, lastEventID: lastEventID,
            blocked: BlockedDirectorySet(), onLateDirectory: nil
        )
    }

    init(
        index: FileIndex,
        exclusions: IndexExclusions,
        crossesVolumes: Bool,
        lastEventID: UInt64,
        blocked: BlockedDirectorySet,
        onLateDirectory: ((IndexBuilder.LateDirectory) -> Void)?
    ) {
        self.index = index
        self.exclusions = exclusions
        self.lastEventID = lastEventID
        builder = IndexBuilder(index: index, exclusions: exclusions, crossesVolumes: crossesVolumes, threadCount: 4)
        builder.blockedDirectories = blocked
        builder.onLateDirectory = onLateDirectory
        disk = GuardedDiskAccess(blocked: blocked)
        disk.onUnblocked = { [weak self] path in self?.onUnblocked?(path) }
    }

    /// 이벤트 묶음 하나를 반영한다. 디스크를 읽으므로 메인 스레드에서 부르지 않는다.
    @discardableResult
    public func apply(_ events: [FileEvent]) -> Outcome {
        var outcome = Outcome()
        var rescans: [String] = []
        var changes: [String: FileEvent] = [:]
        let roots = index.rootPaths

        for event in events {
            if event.flags.contains(.eventIdsWrapped) {
                lastEventID = event.id
            } else {
                lastEventID = max(lastEventID, event.id)
            }
            let flags = event.flags
            if flags.contains(.historyDone) {
                outcome.historyDone = true
                continue
            }
            if flags.contains(.rootChanged) {
                noteRootsChanged(at: event.path, unmounted: false, roots: roots, outcome: &outcome)
                continue
            }
            if !flags.isDisjoint(with: [.mount, .unmount]) {
                outcome.volumesChanged = true
                if flags.contains(.unmount) {
                    noteRootsChanged(at: event.path, unmounted: true, roots: roots, outcome: &outcome)
                }
                continue
            }
            // 제외 폴더 안의 변경은 디스크를 확인하지 않고 버린다. `lstat`만 해도 권한을 묻는 창이 뜰 수 있다.
            if exclusions.coversContents(CanonicalPath.trimmed(event.path), roots: roots) { continue }
            if !flags.isDisjoint(with: [.mustScanSubDirs, .userDropped, .kernelDropped]) {
                if event.id <= coveredThroughEventID, isLargeRescan(event.path) { continue }
                rescans.append(event.path)
                continue
            }
            let path = CanonicalPath.trimmed(event.path)
            if let previous = changes[path] {
                changes[path] = FileEvent(
                    path: path, flags: previous.flags.union(flags), id: event.id, inode: event.inode ?? previous.inode
                )
            } else {
                changes[path] = FileEvent(path: path, flags: flags, id: event.id, inode: event.inode)
            }
        }
        if outcome.needsRebuild { return outcome }

        let blocked = blockedDirectories
        let lost = outcome.lostRoots
        let rescanRoots = collapse(rescans).filter { path in
            !blocked.covers(path) && !lost.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
        }
        changes = changes.filter { path, _ in
            !blocked.covers(path) && !rescanRoots.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
                && !lost.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
        }
        if changes.count == 1, directoryRescanThreshold > 1, let path = changes.keys.first {
            upsert(path, outcome: &outcome)
        } else if !changes.isEmpty {
            applyRenames(&changes, outcome: &outcome)
            applyItemChanges(changes, outcome: &outcome)
        }
        if rescanRoots.isEmpty { return outcome }
        // 루트나 큰 하위 트리를 다시 훑으라면(FSEvents가 그 사이 변경을 합쳐 버린 경우) 한 폴더씩 맞추는 것보다
        // 병렬로 다시 색인하는 편이 몇 배 빠르다(실제 디스크: `/` 전체를 맞추기 몇 분 대 다시 색인 35초).
        // 떼어 낼 수 있는 루트 쪽은 그 루트만 다시 색인하게 넘긴다.
        guard let plan = planRescans(rescanRoots, outcome: &outcome) else {
            outcome.needsRebuild = true
            outcome.rebuildForLargeRescan = true
            return outcome
        }
        for (path, skipping) in plan {
            rescan(path, skipping: skipping, outcome: &outcome)
        }
        return outcome
    }

    // MARK: - 이름 변경

    /// 같은 inode의 이름 변경 두 건(옛 경로는 없고 새 경로는 있음)을 인덱스 안의 이동으로 바꾼다.
    /// 폴더를 옮겨도 아래를 다시 읽지 않아도 된다. 옮긴 폴더는 한 단계만 다시 읽어 확인한다.
    private func applyRenames(_ changes: inout [String: FileEvent], outcome: inout Outcome) {
        var byInode: [UInt64: [String]] = [:]
        for (path, event) in changes where event.flags.contains(.renamed) {
            if let inode = event.inode { byInode[inode, default: []].append(path) }
        }
        for paths in byInode.values where paths.count == 2 {
            let states = paths.map(diskState)
            let present = zip(paths, states).compactMap { path, state -> (String, DiskAttributes)? in
                if case .present(let attributes) = state { return (path, attributes) }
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
                reconcile(newPath, recursive: false, outcome: &outcome)
            }
        }
    }

    // MARK: - 항목별 반영

    private func applyItemChanges(_ changes: [String: FileEvent], outcome: inout Outcome) {
        // 한 폴더에 몰린 변경은 폴더를 한 번 다시 읽는 편이 싸다.
        var byParent: [String: Int] = [:]
        for path in changes.keys {
            if let parent = CanonicalPath.parent(of: path) { byParent[parent, default: 0] += 1 }
        }
        let busyParents = Set(byParent.filter { $0.value >= directoryRescanThreshold }.keys)
        // 부모가 먼저 생기도록 얕은 경로부터.
        let ordered = changes.keys.sorted { depth(of: $0) < depth(of: $1) }
        for path in ordered {
            if let parent = CanonicalPath.parent(of: path), busyParents.contains(parent) { continue }
            upsert(path, outcome: &outcome)
        }
        for parent in busyParents.sorted(by: { depth(of: $0) < depth(of: $1) }) {
            reconcile(parent, recursive: false, outcome: &outcome)
        }
    }

    /// 경로 하나를 디스크 상태에 맞춘다. 있으면 넣거나 고치고, 없으면 지운다.
    func upsert(_ path: String, outcome: inout Outcome) {
        let attributes: DiskAttributes
        switch diskState(path) {
        case .blocked:
            // 열 수 없는 동안은 모른다. 지우지 않는다(열리면 그 폴더를 다시 읽는다).
            return
        case .present(let found):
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
        let newDirectory: IndexStore.ID? = index.writeIfChanged { store, changed in
            if let id = store.lookup(path: path) {
                if store.entryFlags(id).contains(.directory) == isDirectory {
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
            builder.indexContents(of: [(newDirectory, path)], onProgress: nil)
        }
    }

    // MARK: - 도움

    /// 다른 경로 아래에 있는 경로를 뺀다.
    private func collapse(_ paths: [String]) -> [String] {
        let sorted = Set(paths.map(CanonicalPath.trimmed)).sorted { $0.utf8.count < $1.utf8.count }
        var result: [String] = []
        for path in sorted where !result.contains(where: { CanonicalPath.isSameOrDescendant(path, of: $0) }) {
            result.append(path)
        }
        return result
    }

    func depth(of path: String) -> Int {
        path.utf8.reduce(0) { $1 == UInt8(ascii: "/") ? $0 + 1 : $0 }
    }
}
