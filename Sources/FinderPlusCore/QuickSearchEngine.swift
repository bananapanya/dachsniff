import Foundation
import os

/// 퀵서치 엔진. 스냅샷을 읽거나 처음부터 색인하고, FSEvents로 인덱스를 최신으로 유지하며, 검색을 받는다.
/// UI는 이 클래스만 알면 된다. 모든 메서드는 어느 스레드에서 불러도 된다.
public final class QuickSearchEngine {
    public struct Configuration: Equatable {
        /// 색인할 폴더(보통 볼륨 루트). 실제 경로로 정리해서 쓴다.
        public var roots: [String]
        public var exclusions: IndexExclusions
        public var crossesVolumes: Bool
        /// nil이면 스냅샷을 쓰지 않는다(매번 색인).
        public var snapshotURL: URL?
        /// FSEvents 지연(초). 길수록 묶음이 커지고 갱신 비용이 준다.
        public var eventLatency: TimeInterval
        /// 이보다 오래된 스냅샷은 버린다. nil이면 나이를 보지 않는다.
        public var maxSnapshotAge: TimeInterval?
        /// 바뀐 내용이 있으면 이 간격(초)마다 스냅샷을 저장한다. nil이면 `stop`/`saveSnapshot`에서만.
        public var autosaveInterval: TimeInterval?

        public init(
            roots: [String],
            exclusions: IndexExclusions = .default,
            crossesVolumes: Bool = false,
            snapshotURL: URL? = nil,
            eventLatency: TimeInterval = 1.0,
            maxSnapshotAge: TimeInterval? = 30 * 24 * 3600,
            autosaveInterval: TimeInterval? = 600
        ) {
            self.roots = roots
            self.exclusions = exclusions
            self.crossesVolumes = crossesVolumes
            self.snapshotURL = snapshotURL
            self.eventLatency = eventLatency
            self.maxSnapshotAge = maxSnapshotAge
            self.autosaveInterval = autosaveInterval
        }

        /// 스냅샷이 이 설정으로 만든 것인지 가리는 지문.
        var tag: String {
            let parts = [
                "v1", roots.joined(separator: "\u{1}"), exclusions.paths.sorted().joined(separator: "\u{1}"),
                exclusions.directoryNames.sorted().joined(separator: "\u{1}"), crossesVolumes ? "x" : "-",
            ]
            return parts.joined(separator: "\u{2}")
        }
    }

    public enum State: Equatable {
        case idle
        /// 스냅샷을 읽는 중.
        case loading
        /// 처음부터 색인하는 중. 이 동안에도 지금까지 넣은 항목을 검색할 수 있다.
        case building(IndexBuilder.Progress)
        /// 스냅샷(또는 색인) 이후의 변경을 FSEvents 기록에서 재생하는 중.
        case catchingUp
        /// 최신 상태. 이후 변경은 실시간으로 반영한다.
        case ready
        case stopped
    }

    public struct Status: Equatable {
        public var state: State = .idle
        /// 인덱스 항목 수(루트 제외).
        public var entryCount = 0
        /// 마지막 색인에서 권한이 없어 건너뛴 폴더 수. 0보다 크면 전체 디스크 접근 권한을 안내한다.
        public var permissionDeniedCount = 0
        public var deniedPaths: [String] = []
        public var lastEventID: UInt64 = 0
        /// 스냅샷에서 시작했는지.
        public var loadedFromSnapshot = false
        /// 스냅샷을 버린 이유. 없었거나 썼으면 nil.
        public var snapshotRejection: IndexSnapshotError?
        /// 마지막 전체 색인에 걸린 시간(초).
        public var lastBuildDuration: TimeInterval?
        public var lastSaveError: String?
    }

    public let configuration: Configuration
    /// 루트를 실제 경로로 정리한 것.
    let roots: [String]
    let workQueue = DispatchQueue(label: "FinderPlus.QuickSearch.work", qos: .utility)
    let searchQueue = DispatchQueue(label: "FinderPlus.QuickSearch.search", qos: .userInitiated, attributes: .concurrent)

    // 작업 큐에서만 바꾸는 상태.
    var updater: IndexUpdater?
    var stream: FileEventStream?
    var autosaveTimer: DispatchSourceTimer?
    var savedChangeCount = -1

    private let shared = OSAllocatedUnfairLock(initialState: SharedState())

    struct SharedState {
        var index = FileIndex()
        var status = Status()
        var builder: IndexBuilder?
        var latestSearch: SearchCancellation?
        var observers: [UUID: (DispatchQueue, (Status) -> Void)] = [:]
    }

    public init(configuration: Configuration) {
        self.configuration = configuration
        roots = configuration.roots.map(CanonicalPath.resolve)
    }

    deinit {
        stream?.stop()
        autosaveTimer?.cancel()
    }

    // MARK: - 상태

    /// 지금 검색에 쓰는 인덱스. 다시 색인하면 바뀐다.
    public var index: FileIndex { shared.withLock { $0.index } }

    public var status: Status {
        var status = shared.withLock { $0.status }
        status.entryCount = index.count
        return status
    }

    /// 상태가 바뀔 때마다 `queue`에서 알린다. 등록하자마자 현재 상태를 한 번 보낸다.
    public func observeStatus(on queue: DispatchQueue = .main, _ handler: @escaping (Status) -> Void) -> Observation {
        let id = UUID()
        shared.withLock { $0.observers[id] = (queue, handler) }
        let current = status
        queue.async { handler(current) }
        return Observation { [weak self] in
            self?.shared.withLock { _ = $0.observers.removeValue(forKey: id) }
        }
    }

    func updateStatus(_ change: (inout Status) -> Void) {
        let observers: [(DispatchQueue, (Status) -> Void)] = shared.withLock {
            change(&$0.status)
            return Array($0.observers.values)
        }
        let current = status
        for (queue, handler) in observers {
            queue.async { handler(current) }
        }
    }

    func publish(index: FileIndex) {
        shared.withLock { $0.index = index }
    }

    func setBuilder(_ builder: IndexBuilder?) {
        shared.withLock { $0.builder = builder }
    }

    var currentBuilder: IndexBuilder? { shared.withLock { $0.builder } }

    // MARK: - 검색

    /// 바로 검색한다(호출한 스레드에서). 색인 중에도 지금까지 넣은 항목에서 찾는다.
    public func search(_ query: SearchQuery, cancellation: SearchCancellation? = nil) throws -> SearchPage {
        try index.search(query, cancellation: cancellation)
    }

    /// 백그라운드에서 검색하고 `queue`에서 결과를 준다. 새 검색을 부르면 앞 검색은 취소되고 그 완료는 불리지 않는다.
    /// 입력할 때마다 이것을 부르면 된다.
    @discardableResult
    public func searchLatest(
        _ query: SearchQuery,
        on queue: DispatchQueue = .main,
        completion: @escaping (SearchPage) -> Void
    ) -> SearchCancellation {
        let cancellation = SearchCancellation()
        let previous = shared.withLock { state -> SearchCancellation? in
            defer { state.latestSearch = cancellation }
            return state.latestSearch
        }
        previous?.cancel()
        let index = self.index
        searchQueue.async {
            guard let page = try? index.search(query, cancellation: cancellation) else { return }
            queue.async {
                if !cancellation.isCancelled { completion(page) }
            }
        }
        return cancellation
    }
}
