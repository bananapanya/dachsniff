import Foundation
import os

/// 최초 전체 색인. 폴더를 여러 스레드로 나눠 `getattrlistbulk`로 읽고 인덱스에 넣는다.
///
/// - 심볼릭 링크는 따라가지 않는다. 다른 볼륨이 마운트된 폴더는 `crossesVolumes`가 아니면 들어가지 않는다.
/// - 권한이 없는 폴더는 건너뛰고 세어 둔다(UI가 전체 디스크 접근 권한을 안내하는 데 쓴다).
/// - 색인하는 동안에도 인덱스를 검색할 수 있다. 쓰기 잠금은 폴더 여러 개를 모아 한 번에 잡는다.
/// - 폴더 열기가 `blockedOpenTimeout`보다 오래 멈추면(macOS 개인정보 보호 동의 대기, 응답 없는 파일 공급자 등)
///   그 폴더는 기다리지 않는다. 다른 작업자를 하나 더 띄워 색인을 끝내고, 멈춘 폴더는 열리는 대로 나중에 채운다
///   (`onLateDirectory`). 멈춘 시스템 호출은 끊을 수 없으므로 그 스레드만 따로 남는다.
/// - `cancel()`하면 `build`는 곧바로(진행 중인 폴더 하나를 기다리지 않고) 돌아온다. 작업자 스레드는 지금 읽던
///   폴더 하나를 마치고(그 결과는 넣지 않는다) 끝난다. 다 끝났는지는 `waitForWorkers(timeout:)`로 기다린다.
public final class IndexBuilder {
    public struct Progress: Equatable {
        public var directories = 0
        public var entries = 0
        public var permissionDenied = 0
        public var errors = 0
        /// 열기가 멈춰 나중으로 미룬 폴더 수.
        public var blocked = 0

        public init() {}
    }

    public struct Report: Equatable {
        public var progress = Progress()
        /// 권한이 없던 폴더 경로. 처음 `deniedPathLimit`개만 담는다.
        public var deniedPaths: [String] = []
        /// 색인이 끝날 때 아직 열리지 않던 폴더(처음 `deniedPathLimit`개). 멈춘 폴더와, 같은 동의에 묶여 미룬
        /// 형제 폴더다. 열리면 `onLateDirectory`로 알린다. 전체 수는 `progress.blocked`.
        public var blockedPaths: [String] = []
        public var cancelled = false
        public var elapsed: TimeInterval = 0
    }

    /// 멈췄던 폴더 하나의 읽기가 끝났다.
    public struct LateDirectory: Equatable {
        public let path: String
        /// 그 폴더 아래에서 넣은 항목 수.
        public let entries: Int
        /// 결국 권한이 없었다(사용자가 거부 등).
        public let denied: Bool
    }

    /// 폴더 크기 기록이 이 목록으로 "그때는 읽지 못한 폴더"를 가리므로 넉넉히 둔다(실제 디스크에서 백여 개).
    public static let deniedPathLimit = 1_000
    /// 멈춘 폴더 때문에 더 띄우는 작업자의 상한.
    static let maxDetachedWorkers = 64

    public let index: FileIndex
    public let exclusions: IndexExclusions
    public let crossesVolumes: Bool
    public let threadCount: Int
    /// 진행 상황을 알리는 최소 간격(초).
    public var progressInterval: TimeInterval = 0.1
    /// 폴더 열기를 이만큼(초) 기다려도 안 끝나면 멈춘 것으로 보고 미룬다.
    public var blockedOpenTimeout: TimeInterval = 2
    /// 작업자 스레드의 QoS. `.utility` 이하는 디스크 I/O가 묶여 크게 느려진다.
    public var qualityOfService: QualityOfService = .userInitiated
    /// 미뤘던 폴더의 읽기가 끝나면 아무 스레드에서나 불린다. `build`가 돌아온 뒤에도 불릴 수 있다.
    public var onLateDirectory: ((LateDirectory) -> Void)?
    /// 갱신기와 같이 쓰는 막힌 폴더 목록.
    var blockedDirectories = BlockedDirectorySet()
    /// 작업자 스레드의 디스크 I/O를 QoS와 상관없이 묶이지 않게 한다(`setiopolicy_np`).
    public var unthrottledDiskIO = true
    /// 폴더 한 단계를 읽는 함수. 테스트가 멈추는 폴더를 흉내 내려고 바꾼다.
    var lister: (String) -> Result<DirectoryListing, DirectoryScanner.Failure> = DirectoryScanner.list

    private let cancelFlag = OSAllocatedUnfairLock(initialState: false)
    private let runs = OSAllocatedUnfairLock(initialState: [ObjectIdentifier: IndexBuildRun]())
    /// 살아 있는 작업자 스레드 수(떼어 낸 것 포함). `workers`의 잠금으로 지킨다.
    private let workers = NSCondition()
    private var liveWorkers = 0

    public init(
        index: FileIndex,
        exclusions: IndexExclusions = .default,
        crossesVolumes: Bool = false,
        threadCount: Int = max(4, ProcessInfo.processInfo.activeProcessorCount)
    ) {
        self.index = index
        self.exclusions = exclusions
        self.crossesVolumes = crossesVolumes
        self.threadCount = max(1, threadCount)
    }

    /// 진행 중인 `build`를 멈춘다. 곧바로 돌아오게 한다. 이미 넣은 항목은 인덱스에 남는다.
    /// 한 번 취소한 빌더는 다시 쓰지 않는다.
    public func cancel() {
        cancelFlag.withLock { $0 = true }
        for run in runs.withLock({ Array($0.values) }) {
            run.queue.stop()
        }
    }

    public var isCancelled: Bool { cancelFlag.withLock { $0 } }

    /// 이 빌더의 작업자 스레드(멈춰서 떼어 낸 것 포함)가 모두 끝날 때까지 최대 `timeout`초 기다린다. 다 끝났으면 true.
    ///
    /// 볼륨을 꺼내기 전에 그 볼륨의 폴더를 연 스레드가 남지 않았는지 확인하는 데 쓴다. 시스템 호출 안에서 멈춘
    /// 스레드(응답 없는 네트워크 볼륨 등)는 끊을 수 없으므로 그때는 false다.
    public func waitForWorkers(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        workers.lock()
        defer { workers.unlock() }
        while liveWorkers > 0 {
            if !workers.wait(until: deadline) { return liveWorkers == 0 }
        }
        return true
    }

    /// 살아 있는 작업자 스레드 수.
    public var activeWorkerCount: Int {
        workers.lock()
        defer { workers.unlock() }
        return liveWorkers
    }

    func workerStarted() {
        workers.lock()
        liveWorkers += 1
        workers.unlock()
    }

    func workerFinished() {
        workers.lock()
        liveWorkers -= 1
        if liveWorkers == 0 { workers.broadcast() }
        workers.unlock()
    }

    /// 루트마다 인덱스에 루트를 만들고(이미 있으면 비우고 다시) 그 아래를 색인한다. 끝날 때까지 돌아오지 않는다.
    /// `onProgress`는 작업 스레드에서 불린다.
    @discardableResult
    public func build(roots: [String], onProgress: ((Progress) -> Void)? = nil) -> Report {
        var work: [(IndexStore.ID, String)] = []
        for root in roots {
            let path = CanonicalPath.resolve(root)
            let modified = DirectoryScanner.attributes(of: path)?.modified ?? 0
            let id = index.write { store -> IndexStore.ID in
                if let existing = store.roots.first(where: { store.name(of: $0) == path }) {
                    store.removeSubtree(existing)
                }
                return store.addRoot(path: path, modified: modified)
            }
            work.append((id, path))
        }
        return indexContents(of: work, onProgress: onProgress)
    }

    /// 이미 인덱스에 있는 폴더들의 아래를 색인한다. 갱신기가 새로 생긴 폴더에 쓴다.
    @discardableResult
    func indexContents(of directories: [(IndexStore.ID, String)], onProgress: ((Progress) -> Void)?) -> Report {
        let started = DispatchTime.now()
        let run = IndexBuildRun(builder: self, roots: directories, onProgress: onProgress)
        let key = ObjectIdentifier(run)
        runs.withLock { $0[key] = run }
        if isCancelled { run.queue.stop() }
        run.start(workers: threadCount)
        // 끝나기를 기다리면서 멈춘 작업자를 떼어 낸다.
        let tick = min(0.25, max(0.02, blockedOpenTimeout / 4))
        while !run.queue.waitUntilDone(timeout: tick) {
            run.detachBlockedWorkers(olderThan: blockedOpenTimeout)
        }
        runs.withLock { _ = $0.removeValue(forKey: key) }
        var report = run.report()
        report.cancelled = isCancelled
        report.elapsed = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1e9
        onProgress?(report.progress)
        return report
    }

    /// 제외할 폴더를 목록에서 빼고, 남은 폴더 항목의 전체 경로를 돌려준다(파일 자리는 nil).
    func filterExcluded(_ listing: inout DirectoryListing, parentPath: String) -> [String?] {
        var kept: [DirectoryListing.Item] = []
        var paths: [String?] = []
        kept.reserveCapacity(listing.items.count)
        paths.reserveCapacity(listing.items.count)
        let prefix = parentPath == "/" ? "/" : parentPath + "/"
        for (position, item) in listing.items.enumerated() {
            guard item.isDirectory else {
                kept.append(item)
                paths.append(nil)
                continue
            }
            let name = listing.name(at: position)
            let path = prefix + name
            if exclusions.excludesDirectory(path: path, name: name) { continue }
            kept.append(item)
            paths.append(path)
        }
        listing.items = kept
        return paths
    }

    /// 하위 폴더로 내려갈지(마운트 지점은 `crossesVolumes`일 때만).
    func descends(into item: DirectoryListing.Item) -> Bool {
        item.isDirectory && (!item.isMountPoint || crossesVolumes)
    }
}
