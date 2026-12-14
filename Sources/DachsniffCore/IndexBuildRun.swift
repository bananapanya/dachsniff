import Foundation
import os

/// `IndexBuilder`의 순회 한 번. 작업자 스레드, 모아서 넣기, 멈춘 폴더 떼어 내기를 맡는다.
final class IndexBuildRun {
    typealias Item = (id: IndexStore.ID, path: String)

    /// 읽었지만 아직 인덱스에 넣지 않은 폴더 하나.
    struct Pending {
        let item: Item
        let listing: DirectoryListing
        let childPaths: [String?]
    }

    /// 작업자 하나의 상태. 감시자가 멈춘 작업자를 떼어 낼 때 그 작업자가 모아 둔 것도 가져간다.
    final class Worker {
        struct State {
            var batch: [Pending] = []
            var batchEntries = 0
            var inFlight: (path: String, since: UInt64)?
            var detached = false
        }

        let state = OSAllocatedUnfairLock(initialState: State())
    }

    private struct Shared {
        var progress = IndexBuilder.Progress()
        var deniedPaths: [String] = []
        var blockedPaths: [String] = []
        var lastReport: UInt64 = 0
        var workers: [Worker] = []
        var detachedCount = 0
    }

    /// 쓰기 잠금 한 번에 넣을 양.
    static let batchEntryLimit = 8192
    static let batchDirectoryLimit = 512

    let builder: IndexBuilder
    let queue: TraversalQueue<Item>
    private let onProgress: ((IndexBuilder.Progress) -> Void)?
    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    private let siblings = BlockedSiblingGate()

    init(builder: IndexBuilder, roots: [Item], onProgress: ((IndexBuilder.Progress) -> Void)?) {
        self.builder = builder
        queue = TraversalQueue(roots)
        self.onProgress = onProgress
    }

    func start(workers count: Int) {
        for _ in 0..<count { spawnWorker() }
    }

    func report() -> IndexBuilder.Report {
        shared.withLock {
            IndexBuilder.Report(progress: $0.progress, deniedPaths: $0.deniedPaths, blockedPaths: $0.blockedPaths)
        }
    }

    // MARK: - 작업자

    private func spawnWorker() {
        let worker = Worker()
        shared.withLock { $0.workers.append(worker) }
        let unthrottled = builder.unthrottledDiskIO
        builder.workerStarted()
        let thread = Thread { [self] in
            defer { builder.workerFinished() }
            // 낮은 QoS 스레드의 디스크 I/O는 macOS가 묶는다(utility에서 측정 8배 느림). CPU 우선순위는 낮게 두되
            // I/O는 묶이지 않게 해서, 색인이 빠르면서도 검색·UI에 CPU를 양보하게 한다.
            if unthrottled { setiopolicy_np(IOPOL_TYPE_DISK, IOPOL_SCOPE_THREAD, IOPOL_IMPORTANT) }
            work(worker)
        }
        thread.name = "Dachsniff.IndexBuilder"
        thread.qualityOfService = builder.qualityOfService
        thread.start()
    }

    private func work(_ worker: Worker) {
        while true {
            let holding = worker.state.withLock { !$0.batch.isEmpty }
            switch queue.next(holding: holding) {
            case .done:
                return
            case .flushFirst:
                flush(worker.state.withLock { Self.takeBatch(&$0) })
            case .item(let item):
                if siblings.deferIfSuspect(item) {
                    recordBlocked(item.path)
                    queue.finish()
                    continue
                }
                let now = DispatchTime.now().uptimeNanoseconds
                worker.state.withLock { $0.inFlight = (item.path, now) }
                let result = builder.lister(item.path)
                let detached = worker.state.withLock { state -> Bool in
                    state.inFlight = nil
                    return state.detached
                }
                if detached {
                    // 감시자가 이 작업과 모아 둔 것을 이미 넘겨받았다. 이 폴더 아래는 혼자 마저 읽고,
                    // 같은 동의에 묶여 미뤘던 형제도 이어서 읽은 뒤 끝낸다.
                    let late = IndexLateTraversal(builder: builder)
                    late.finish(item, first: result)
                    for sibling in siblings.release(item.path) {
                        late.finish(sibling, first: nil)
                    }
                    return
                }
                handle(item, result, worker)
            }
        }
    }

    private static func takeBatch(_ state: inout Worker.State) -> [Pending] {
        defer {
            state.batch = []
            state.batchEntries = 0
        }
        return state.batch
    }

    private func handle(_ item: Item, _ result: Result<DirectoryListing, DirectoryScanner.Failure>, _ worker: Worker) {
        switch result {
        case .success(var listing):
            let childPaths = builder.filterExcluded(&listing, parentPath: item.path)
            let pending = Pending(item: item, listing: listing, childPaths: childPaths)
            let full: Bool = worker.state.withLock {
                $0.batch.append(pending)
                $0.batchEntries += pending.listing.items.count
                return $0.batchEntries >= Self.batchEntryLimit || $0.batch.count >= Self.batchDirectoryLimit
            }
            if full { flush(worker.state.withLock { Self.takeBatch(&$0) }) }
        case .failure(.permissionDenied):
            shared.withLock {
                $0.progress.permissionDenied += 1
                if $0.deniedPaths.count < IndexBuilder.deniedPathLimit { $0.deniedPaths.append(item.path) }
            }
            queue.finish()
        case .failure:
            shared.withLock { $0.progress.errors += 1 }
            queue.finish()
        }
    }

    /// 모아 둔 폴더들을 쓰기 잠금 한 번에 넣고 하위 폴더를 더미에 올린다.
    private func flush(_ batch: [Pending]) {
        guard !batch.isEmpty else { return }
        guard !queue.isStopped else {
            queue.finish(batch.count)
            return
        }
        var subdirectories: [Item] = []
        var entries = 0
        builder.index.write { store in
            // 쓰기 잠금 안에서 다시 본다. 취소한 뒤 그 루트를 지우는 쪽(엔진의 볼륨 루트 제거)이 이 잠금을 잡으므로,
            // 지워져 다른 항목에 다시 쓰인 ID 아래에 넣는 일이 없다.
            guard !queue.isStopped else { return }
            for pending in batch where store.isLive(pending.item.id) {
                let ids = store.insertMerging(pending.listing, parent: pending.item.id)
                entries += ids.count
                for (position, entry) in pending.listing.items.enumerated() where builder.descends(into: entry) {
                    if let path = pending.childPaths[position] { subdirectories.append((ids[position], path)) }
                }
            }
        }
        queue.push(subdirectories)
        // 마지막 finish가 빌더를 깨운다. 집계와 알림부터 끝내야 준비 완료 뒤 다시 색인 중으로 돌아가지 않는다.
        reportProgress(directories: batch.count, entries: entries)
        queue.finish(batch.count)
    }

    private func reportProgress(directories: Int, entries: Int) {
        let interval = UInt64(builder.progressInterval * 1e9)
        let snapshot: IndexBuilder.Progress? = shared.withLock {
            $0.progress.directories += directories
            $0.progress.entries += entries
            let now = DispatchTime.now().uptimeNanoseconds
            guard onProgress != nil, now - $0.lastReport >= interval else { return nil }
            $0.lastReport = now
            return $0.progress
        }
        if let snapshot { onProgress?(snapshot) }
    }

    // MARK: - 멈춘 작업자

    private func recordBlocked(_ path: String) {
        builder.blockedDirectories.insert(path)
        shared.withLock {
            $0.progress.blocked += 1
            if $0.blockedPaths.count < IndexBuilder.deniedPathLimit { $0.blockedPaths.append(path) }
        }
    }

    /// 폴더 열기가 `olderThan`초 넘게 안 끝난 작업자를 떼어 낸다. 그 작업자가 모아 둔 것은 대신 넣고,
    /// 빈자리는 새 작업자로 채운다. 순회는 그 폴더를 기다리지 않고 끝날 수 있다.
    func detachBlockedWorkers(olderThan timeout: TimeInterval) {
        let now = DispatchTime.now().uptimeNanoseconds
        let limit = UInt64(timeout * 1e9)
        let workers = shared.withLock { $0.workers }
        for worker in workers {
            let taken: (path: String, batch: [Pending])? = worker.state.withLock { state in
                // 작업자가 `now`를 잰 뒤에 시작했을 수 있다(그때는 since > now).
                guard !state.detached, let inFlight = state.inFlight, now > inFlight.since,
                      now - inFlight.since >= limit else { return nil }
                state.detached = true
                return (inFlight.path, Self.takeBatch(&state))
            }
            guard let taken else { continue }
            siblings.noteBlocked(taken.path)
            recordBlocked(taken.path)
            let spawn: Bool = shared.withLock {
                $0.workers.removeAll { $0 === worker }
                $0.detachedCount += 1
                // 상한을 넘어도 남은 작업자가 하나도 없으면 띄운다(아니면 순회가 멈춘다).
                return $0.detachedCount <= IndexBuilder.maxDetachedWorkers || $0.workers.isEmpty
            }
            flush(taken.batch)
            queue.finish()
            if spawn && !queue.isStopped { spawnWorker() }
        }
    }
}
