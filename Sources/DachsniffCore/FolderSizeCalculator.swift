import Foundation

/// 폴더 크기 집계 값.
public struct FolderSizeTotals: Equatable {
    /// 폴더 안의 모든 항목 수(하위 폴더 포함, 시작 폴더 자신은 제외).
    public var itemCount = 0
    /// 파일의 논리 크기 합계(바이트).
    public var logicalBytes: Int64 = 0
    /// 디스크 점유 크기 합계(바이트).
    public var bytesOnDisk: Int64 = 0
    /// 읽지 못해 건너뛴 항목·폴더 수. 크기가 실제보다 작을 수 있다는 표시에 쓴다.
    public var unreadableCount = 0

    public init() {}

    public init(itemCount: Int, logicalBytes: Int64, bytesOnDisk: Int64, unreadableCount: Int = 0) {
        self.itemCount = itemCount
        self.logicalBytes = logicalBytes
        self.bytesOnDisk = bytesOnDisk
        self.unreadableCount = unreadableCount
    }
}

public enum FolderSizeResult: Equatable {
    case finished(FolderSizeTotals)
    /// 취소됐다. 값은 취소 시점까지의 집계.
    case cancelled(FolderSizeTotals)
}

/// 진행 중인 계산. 어느 스레드에서든 `cancel()`을 부를 수 있다.
public final class FolderSizeTask {
    private let lock = NSLock()
    private var cancelled = false

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

/// 폴더를 훑어 크기를 센다. 심볼릭 링크는 따라가지 않고(링크 자체만 센다), 읽을 수 없는 항목은 건너뛴다.
///
/// 하드 링크는 중복 제거하지 않고, 마운트 지점은 넘어서 센다.
public struct FolderSizeCalculator {
    public init() {}

    /// 백그라운드에서 계산하고 콜백은 `callbackQueue`(기본: 메인)로 보낸다.
    ///
    /// - Parameters:
    ///   - forListing: 목록의 색인 크기처럼 현재 볼륨의 파일 할당량만 합한다.
    ///   - onProgress: 대략 `progressInterval`초마다 현재까지의 집계를 받는다.
    ///   - completion: 끝나거나 취소되면 정확히 한 번 불린다. 취소 뒤에는 `onProgress`가 오지 않는다.
    @discardableResult
    public func start(
        _ url: URL,
        forListing: Bool = false,
        progressInterval: TimeInterval = 0.1,
        callbackQueue: DispatchQueue = .main,
        onProgress: @escaping (FolderSizeTotals) -> Void,
        completion: @escaping (FolderSizeResult) -> Void
    ) -> FolderSizeTask {
        let task = FolderSizeTask()
        DispatchQueue.global(qos: forListing ? .utility : .userInitiated).async {
            let result = Self.calculate(
                url, forListing: forListing,
                progressInterval: progressInterval,
                isCancelled: { task.isCancelled },
                onProgress: { totals in
                    callbackQueue.async { if !task.isCancelled { onProgress(totals) } }
                }
            )
            callbackQueue.async { completion(result) }
        }
        return task
    }

    /// 호출한 스레드에서 끝까지 계산한다(테스트와 백그라운드 작업용).
    public static func calculate(
        _ url: URL,
        forListing: Bool = false,
        progressInterval: TimeInterval = 0.1,
        isCancelled: () -> Bool = { false },
        onProgress: (FolderSizeTotals) -> Void = { _ in }
    ) -> FolderSizeResult {
        var totals = FolderSizeTotals()

        if isCancelled() { return .cancelled(totals) }
        // 시작 지점이 링크이면 링크 하나로 취급한다.
        var rootInfo = stat()
        if lstat(url.path, &rootInfo) != 0 {
            totals.unreadableCount = 1
            return .finished(totals)
        }
        if rootInfo.st_mode & S_IFMT != S_IFDIR {
            add(rootInfo, isDirectory: false, to: &totals)
            return .finished(totals)
        }

        guard let walker = Walker(path: url.path, stayingOnVolume: forListing) else {
            totals.unreadableCount = 1
            return .finished(totals)
        }
        var lastReport = Date()
        while let entry = walker.next() {
            if isCancelled() { return .cancelled(totals) }
            switch entry {
            case .item(let info, let isDirectory):
                totals.itemCount += 1
                if !forListing || !isDirectory { add(info, isDirectory: isDirectory, to: &totals) }
            case .unreadable:
                totals.unreadableCount += 1
            }
            let now = Date()
            if now.timeIntervalSince(lastReport) >= progressInterval {
                lastReport = now
                onProgress(totals)
            }
        }
        return isCancelled() ? .cancelled(totals) : .finished(totals)
    }

    private static func add(_ info: stat, isDirectory: Bool, to totals: inout FolderSizeTotals) {
        if !isDirectory { totals.logicalBytes += Int64(info.st_size) }
        totals.bytesOnDisk += Int64(info.st_blocks) * 512
    }
}

/// `fts`로 폴더를 한 항목씩 훑는다. 링크는 따라가지 않는다.
private final class Walker {
    enum Entry {
        case item(stat, isDirectory: Bool)
        /// 읽지 못한 항목. 폴더는 `fts`가 읽기 실패 전에 `FTS_D`로 한 번 돌려주므로 여기서는 개수만 센다.
        case unreadable
    }

    private var handle: UnsafeMutablePointer<FTS>?

    init?(path: String, stayingOnVolume: Bool) {
        let cPath = strdup(path)
        defer { free(cPath) }
        // fts_open은 nil로 끝나는 경로 배열을 받는다.
        var paths: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
        handle = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | (stayingOnVolume ? FTS_XDEV : 0), nil)
        if handle == nil { return nil }
    }

    deinit {
        if let handle { fts_close(handle) }
    }

    /// 다음 항목. 시작 폴더 자신과 폴더를 빠져나올 때의 후위 방문은 건너뛴다.
    func next() -> Entry? {
        guard let handle else { return nil }
        while let entry = fts_read(handle) {
            let info = entry.pointee
            switch Int32(info.fts_info) {
            case FTS_DP:
                continue
            case FTS_D:
                if info.fts_level == 0 { continue }
                return .item(info.fts_statp.pointee, isDirectory: true)
            case FTS_DNR, FTS_ERR, FTS_NS:
                return .unreadable
            default:
                return .item(info.fts_statp.pointee, isDirectory: false)
            }
        }
        return nil
    }
}
