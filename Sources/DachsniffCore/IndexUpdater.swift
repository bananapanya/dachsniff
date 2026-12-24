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
    /// 다시 훑을 하위 트리의 항목이 이보다 많으면 큰 범위로 본다.
    public var largeRescanEntryCount = 100_000
    /// 한 폴더에 이만큼 이상 변경이 몰리면 항목별로 처리하지 않고 폴더를 한 번 다시 읽는다. 큰 폴더는 더 많이 몰려야 한다.
    public var directoryRescanThreshold = 32
    /// 이만큼 몰리면 폴더 크기와 상관없이 다시 읽는다.
    public var largeDirectoryRescanThreshold = 500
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
    /// 막혀 있는 동안 그 아래의 변경을 건너뛴 폴더. 열리면 엔진이 다시 읽는다.
    var skippedDirectories: Set<String> = []
    /// 마지막으로 다시 읽은 폴더와 읽기 직전의 이벤트 ID. 그 ID까지의 변경은 읽은 목록에 이미 들어 있다.
    var lastListing: (path: String, eventID: UInt64)?
    /// 빌더가 취소되어 변경을 다 반영하지 못했다. 인덱스가 `lastEventID`까지 맞지 않으므로 저장하지 않는다.
    var wasInterrupted = false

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
            if !flags.isDisjoint(with: .rescans) {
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

        let lost = outcome.lostRoots
        let rescanRoots = collapse(rescans).filter { path in
            !skipsBlocked(path) && !lost.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
        }
        changes = changes.filter { path, _ in
            !rescanRoots.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
                && !lost.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
        }
        if changes.count == 1, directoryRescanThreshold > 1, let (path, event) = changes.first {
            upsert(path, flags: event.flags, outcome: &outcome)
        } else if !changes.isEmpty {
            applyRenames(&changes, outcome: &outcome)
            applyItemChanges(changes, outcome: &outcome)
        }
        for (path, skipping) in planRescans(rescanRoots, outcome: &outcome) {
            rescan(path, skipping: skipping, outcome: &outcome)
        }
        return outcome
    }
}
