import Foundation
import os

/// 최초 전체 색인. 폴더를 여러 스레드로 나눠 `getattrlistbulk`로 읽고 인덱스에 넣는다.
///
/// - 심볼릭 링크는 따라가지 않는다. 다른 볼륨이 마운트된 폴더는 `crossesVolumes`가 아니면 들어가지 않는다.
/// - 권한이 없는 폴더는 건너뛰고 세어 둔다(UI가 전체 디스크 접근 권한을 안내하는 데 쓴다).
/// - 색인하는 동안에도 인덱스를 검색할 수 있다(폴더 하나씩 쓰기 잠금을 잡고 넣는다).
public final class IndexBuilder {
    public struct Progress: Equatable {
        public var directories = 0
        public var entries = 0
        public var permissionDenied = 0
        public var errors = 0

        public init() {}
    }

    public struct Report: Equatable {
        public var progress = Progress()
        /// 권한이 없던 폴더 경로. 처음 `deniedPathLimit`개만 담는다.
        public var deniedPaths: [String] = []
        public var cancelled = false
        public var elapsed: TimeInterval = 0
    }

    public static let deniedPathLimit = 100

    public let index: FileIndex
    public let exclusions: IndexExclusions
    public let crossesVolumes: Bool
    public let threadCount: Int
    /// 진행 상황을 알리는 최소 간격(초).
    public var progressInterval: TimeInterval = 0.1
    private let cancelFlag = OSAllocatedUnfairLock(initialState: false)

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

    /// 진행 중인 `build`를 멈춘다. 이미 넣은 항목은 인덱스에 남는다. 한 번 취소한 빌더는 다시 쓰지 않는다.
    public func cancel() {
        cancelFlag.withLock { $0 = true }
    }

    public var isCancelled: Bool { cancelFlag.withLock { $0 } }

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

    /// 이미 인덱스에 있는 (비어 있는) 폴더들의 아래를 색인한다. 갱신기가 새로 생긴 폴더에 쓴다.
    @discardableResult
    func indexContents(of directories: [(IndexStore.ID, String)], onProgress: ((Progress) -> Void)?) -> Report {
        let started = DispatchTime.now()
        let queue = TraversalQueue(directories)
        let state = OSAllocatedUnfairLock(initialState: BuildState())
        DispatchQueue.concurrentPerform(iterations: threadCount) { _ in
            while let item = queue.next() {
                if isCancelled {
                    queue.stop()
                } else {
                    process(item, queue: queue, state: state, onProgress: onProgress)
                }
                queue.finishOne()
            }
        }
        var report = state.withLock { Report(progress: $0.progress, deniedPaths: $0.deniedPaths) }
        report.cancelled = isCancelled
        report.elapsed = Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1e9
        onProgress?(report.progress)
        return report
    }

    // MARK: - 폴더 하나

    private struct BuildState {
        var progress = Progress()
        var deniedPaths: [String] = []
        var lastReport: UInt64 = 0
    }

    private func process(
        _ item: (id: IndexStore.ID, path: String),
        queue: TraversalQueue<(IndexStore.ID, String)>,
        state: OSAllocatedUnfairLock<BuildState>,
        onProgress: ((Progress) -> Void)?
    ) {
        var listing: DirectoryListing
        switch DirectoryScanner.list(item.path) {
        case .success(let result):
            listing = result
        case .failure(.permissionDenied):
            state.withLock {
                $0.progress.permissionDenied += 1
                if $0.deniedPaths.count < Self.deniedPathLimit { $0.deniedPaths.append(item.path) }
            }
            return
        case .failure:
            state.withLock { $0.progress.errors += 1 }
            return
        }

        let childPaths = filterExcluded(&listing, parentPath: item.path)
        let ids = index.write { store in
            store.isLive(item.id) ? store.insert(listing, parent: item.id) : []
        }
        var subdirectories: [(IndexStore.ID, String)] = []
        for (position, entry) in listing.items.enumerated() where position < ids.count && entry.isDirectory {
            guard !entry.isMountPoint || crossesVolumes, let path = childPaths[position] else { continue }
            subdirectories.append((ids[position], path))
        }
        queue.push(subdirectories)

        let snapshot: Progress? = state.withLock {
            $0.progress.directories += 1
            $0.progress.entries += ids.count
            let now = DispatchTime.now().uptimeNanoseconds
            guard onProgress != nil, now - $0.lastReport >= UInt64(progressInterval * 1e9) else { return nil }
            $0.lastReport = now
            return $0.progress
        }
        if let snapshot { onProgress?(snapshot) }
    }

    /// 제외할 폴더를 목록에서 빼고, 남은 폴더 항목의 전체 경로를 돌려준다(파일 자리는 nil).
    func filterExcluded(_ listing: inout DirectoryListing, parentPath: String) -> [String?] {
        var kept: [DirectoryListing.Item] = []
        var paths: [String?] = []
        kept.reserveCapacity(listing.items.count)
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
}
