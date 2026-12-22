import Foundation

/// 크기는 같고 수정일만 다른 파일을 읽어 내용이 정말 다른지 가린다. 내용까지 비교하기로 했으면 수정일이 같은 파일도 읽는다.
///
/// 작은 파일부터 읽어 목록이 빨리 줄게 한다. iCloud에만 있는 파일은 읽으면 내려받게 되므로 읽지 않고 `.unknown`으로 둔다.
public final class FolderContentChecker {
    public struct Progress: Equatable {
        public var checkedCount = 0
        public var totalCount = 0
        public var checkedBytes: Int64 = 0
        public var totalBytes: Int64 = 0

        public init() {}
    }

    private struct Job {
        let id: Int
        let bytes: Int64
    }

    private struct Shared {
        var progress = Progress()
        var results: [Int: FolderContentMatch] = [:]
        var lastPublished = Date.distantPast
    }

    private static let workerCount = 4
    /// 이보다 큰 파일은 한 번에 한 쌍만 읽는다. 하드디스크에서 여럿을 함께 읽으면 오히려 느리다.
    private static let largeFile: Int64 = 8 << 20

    private let comparison: FolderComparison
    private let roots: BothSides<String>
    private let identities: BothSides<FileItemIdentity?>
    private let queue: TraversalQueue<Job>
    private let cancellation: SearchCancellation
    private let onUpdate: ([Int: FolderContentMatch], Progress) -> Void
    private let lock = NSLock()
    private let largeFileLock = NSLock()
    private var shared = Shared()

    /// - Parameter onUpdate: 새로 가린 줄(`FolderCompareRow.id`)과 진행률. 0.2초에 한 번까지, 읽는 스레드에서 불린다.
    public init(
        _ comparison: FolderComparison, cancellation: SearchCancellation = SearchCancellation(),
        onUpdate: @escaping ([Int: FolderContentMatch], Progress) -> Void
    ) {
        roots = comparison.roots.map { FileSystemPrimitives.realPath($0) ?? $0.path }
        identities = roots.map { FileItemIdentity(URL(fileURLWithPath: $0)) }
        self.comparison = comparison
        var jobs = comparison.pendingContents.map { id, files in Job(id: id, bytes: files.reduce(0) { $0 + $1.size }) }
        jobs += (0..<comparison.unchecked.count).map { index in
            Job(id: comparison.firstUncheckedID + index, bytes: comparison.unchecked.contents(at: index).reduce(0) { $0 + $1.size })
        }
        // 더미는 뒤에서부터 꺼낸다.
        queue = TraversalQueue(jobs.sorted { $0.bytes > $1.bytes })
        self.cancellation = cancellation
        self.onUpdate = onUpdate
        shared.progress.totalCount = jobs.count
        shared.progress.totalBytes = jobs.reduce(0) { $0 + $1.bytes }
    }

    /// 끝나거나 취소될 때까지 부른 스레드를 막는다. 마지막 결과까지 `onUpdate`로 알린 뒤 돌아온다.
    /// - Returns: 끝까지 읽었는지. 취소했으면 false.
    @discardableResult
    public func run() -> Bool {
        for _ in 0..<Self.workerCount {
            let thread = Thread { [self] in work() }
            thread.name = "Dachsniff.FolderContents"
            thread.qualityOfService = .utility
            thread.start()
        }
        while !queue.waitUntilDone(timeout: 0.1) {
            if cancellation.isCancelled { queue.stop() }
        }
        publish(force: true)
        return !cancellation.isCancelled
    }

    /// 읽는 동안 사라진 쪽(디스크를 뽑았거나 네트워크가 끊겼다). `run`이 끝난 뒤 백그라운드에서 부른다.
    public func disconnectedSide() -> FolderCompareSide? {
        FolderCompareSide.allCases.first { side in
            FileItemIdentity(URL(fileURLWithPath: roots[side])).map { $0 != identities[side] } ?? true
        }
    }

    private func work() {
        // 확인하는 사이 iCloud로 올라간 파일을 다시 내려받지 않게, 이 스레드에서는 아예 막는다.
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        let reader = FileContentReader(isCancelled: { [cancellation] in cancellation.isCancelled })
        while case .item(let job) = queue.next() {
            let result = check(job, with: reader)
            if !cancellation.isCancelled {
                locked {
                    $0.results[job.id] = result
                    $0.progress.checkedCount += 1
                }
                publish()
            }
            queue.finish()
        }
    }

    /// 하나라도 다르면 다르다. 다 읽지 못했으면 같다고 하지 않는다.
    /// 손상됐을 수 있는지를 놓치지 않게, 수정일이 같은 파일부터 읽는다(목록에서 앞에 있다).
    private func check(_ job: Job, with reader: FileContentReader) -> FolderContentMatch {
        var result = FolderContentMatch.same
        var remaining = job.bytes
        defer { locked { $0.progress.checkedBytes += remaining } }
        let files = comparison.pendingContents[job.id] ?? comparison.unchecked.contents(at: job.id - comparison.firstUncheckedID)
        for file in files {
            if file.size > Self.largeFile { largeFileLock.lock() }
            defer { if file.size > Self.largeFile { largeFileLock.unlock() } }
            let match = reader.compare(
                CanonicalPath.child(file.paths.left, of: roots.left), CanonicalPath.child(file.paths.right, of: roots.right)
            ) { [self] bytes in
                let counted = min(bytes, remaining)
                remaining -= counted
                locked { $0.progress.checkedBytes += counted }
                publish()
            }
            if match == .different {
                if hasChanged(file) { return .changed }
                return file.looksSame ? .damaged : .different
            }
            if match == .unknown { result = .unknown }
            if cancellation.isCancelled { return .unknown }
        }
        return result
    }

    /// 목록을 만든 뒤에 바뀌었는지. 읽는 데 몇 시간이 걸릴 수 있어, 그사이 고친 파일을 손상됐다고 하지 않게 한다.
    private func hasChanged(_ file: PendingContent) -> Bool {
        FolderCompareSide.allCases.contains { side in
            guard let now = DirectoryScanner.attributes(of: CanonicalPath.child(file.paths[side], of: roots[side])) else { return true }
            return now.size != file.size || now.modified != file.modified[side]
        }
    }

    private func locked<Result>(_ body: (inout Shared) -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body(&shared)
    }

    private func publish(force: Bool = false) {
        let now = Date()
        let update: ([Int: FolderContentMatch], Progress)? = locked {
            // 취소한 뒤에는 응답 없는 볼륨에서 늦게 돌아온 스레드가 알리지 않게 한다.
            guard force || !cancellation.isCancelled && now.timeIntervalSince($0.lastPublished) >= 0.2 else { return nil }
            $0.lastPublished = now
            defer { $0.results = [:] }
            return ($0.results, $0.progress)
        }
        if let update { onUpdate(update.0, update.1) }
    }
}

/// 두 파일을 앞에서부터 함께 읽어 비교한다. 버퍼를 다시 쓰므로 스레드마다 하나씩 둔다.
final class FileContentReader {
    private static let chunk = 1 << 20
    private let buffers = BothSides(
        left: UnsafeMutableRawPointer.allocate(byteCount: chunk, alignment: 16),
        right: UnsafeMutableRawPointer.allocate(byteCount: chunk, alignment: 16))
    private let isCancelled: () -> Bool

    init(isCancelled: @escaping () -> Bool = { false }) {
        self.isCancelled = isCancelled
    }

    deinit {
        buffers.left.deallocate()
        buffers.right.deallocate()
    }

    /// - Parameter onRead: 한쪽에서 새로 읽은 바이트 수.
    func compare(_ left: String, _ right: String, onRead: (Int64) -> Void = { _ in }) -> FolderContentMatch {
        guard let first = open(left) else { return .unknown }
        defer { close(first.descriptor) }
        guard let second = open(right) else { return .unknown }
        defer { close(second.descriptor) }
        if first.info.st_dev == second.info.st_dev, first.info.st_ino == second.info.st_ino { return .same }
        if first.info.st_size != second.info.st_size { return .different }
        while true {
            if isCancelled() { return .unknown }
            guard let count = fill(buffers.left, from: first.descriptor),
                  let other = fill(buffers.right, from: second.descriptor) else { return .unknown }
            if count != other || memcmp(buffers.left, buffers.right, count) != 0 { return .different }
            onRead(Int64(count))
            if count < Self.chunk { return .same }
        }
    }

    private func open(_ path: String) -> (descriptor: Int32, info: stat)? {
        var info = stat()
        // 내용이 iCloud에만 있으면 여는 것만으로 내려받을 수 있다.
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let descriptor = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        guard fstat(descriptor, &info) == 0 else {
            close(descriptor)
            return nil
        }
        // 큰 파일을 훑으면서 다른 앱이 쓰던 캐시를 밀어내지 않는다.
        _ = fcntl(descriptor, F_NOCACHE, 1)
        return (descriptor, info)
    }

    /// 버퍼를 채운다. 파일 끝이면 덜 채운다. 읽지 못하면 nil.
    private func fill(_ buffer: UnsafeMutableRawPointer, from descriptor: Int32) -> Int? {
        var filled = 0
        while filled < Self.chunk {
            let count = read(descriptor, buffer + filled, Self.chunk - filled)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            filled += count
        }
        return filled
    }
}
