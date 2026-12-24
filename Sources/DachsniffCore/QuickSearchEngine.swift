import Foundation
import os

/// 퀵서치 엔진. 스냅샷을 읽거나 처음부터 색인하고, FSEvents로 인덱스를 최신으로 유지하며, 검색을 받는다.
/// UI는 이 클래스만 알면 된다. 모든 메서드는 어느 스레드에서 불러도 된다(`releaseVolumeRoot`만 기다린다).
///
/// 루트는 두 가지다.
/// - 기본 루트(`Configuration.roots`, 앱은 `/`): 스냅샷에 저장하고 다시 켤 때 그 뒤 변경만 재생한다. 바뀌면 다시 색인한다.
/// - 볼륨 루트(`setVolumeRoots`, 외장·네트워크 볼륨): 연결되는 대로 지금 인덱스에 더해 훑고, 해제되면 뺀다.
///   스냅샷 지문에 들지 않아 연결·해제가 기본 루트의 다시 색인을 부르지 않는다. 스냅샷에서 되살리지 않는다.
///   인덱스는 하나이므로 검색은 두 쪽을 함께 찾는다. `SearchQuery.underPath`가 기본 루트(`/`)면 볼륨 항목은 빠진다
///   (볼륨 루트는 인덱스에서 따로 선 나무다). 루트 항목 자신은 결과에 나오지 않는다.
public final class QuickSearchEngine {
    public struct Configuration: Equatable {
        /// 색인할 기본 폴더(보통 `/`). 실제 경로로 정리해서 쓴다. 외장·네트워크 볼륨은 여기 넣지 않고 `setVolumeRoots`로 준다.
        public var roots: [String]
        public var exclusions: IndexExclusions
        public var crossesVolumes: Bool
        /// nil이면 스냅샷을 쓰지 않는다(매번 색인).
        public var snapshotURL: URL?
        /// FSEvents 지연(초). 길수록 묶음이 커지고 갱신 비용이 준다.
        public var eventLatency: TimeInterval
        /// 이보다 오래된 스냅샷은 버린다. nil이면 나이를 보지 않는다.
        public var maxSnapshotAge: TimeInterval?
        /// 바뀐 내용이 있으면 이 간격(초)마다 스냅샷을 저장한다. 한 번에 수백 MB를 쓰므로 길게 둔다. 저장 없이 죽으면 다음 시작에
        /// 그동안의 변경을 재생하는데, 밤새 꺼 두었다 켤 때와 같은 일이다. 전체를 훑은 지 오래됐는지도 이때 본다.
        /// nil이면 색인 직후와 `stop`/`saveSnapshot`에서만.
        public var autosaveInterval: TimeInterval?
        /// 색인·저장 작업의 QoS. `.utility` 이하에서는 macOS가 디스크 I/O를 묶고 효율 코어로 보내
        /// 실제 디스크 전체 색인이 몇 배(측정 8배) 느려지므로 기본은 `.userInitiated`다. 한 번 몰아서 하고 끝나는 일이다.
        public var indexingQualityOfService: QualityOfService = .userInitiated

        public init(
            roots: [String],
            exclusions: IndexExclusions = .default,
            crossesVolumes: Bool = false,
            snapshotURL: URL? = nil,
            eventLatency: TimeInterval = 1.0,
            maxSnapshotAge: TimeInterval? = 30 * 24 * 3600,
            autosaveInterval: TimeInterval? = 6 * 3600
        ) {
            self.roots = roots
            self.exclusions = exclusions
            self.crossesVolumes = crossesVolumes
            self.snapshotURL = snapshotURL
            self.eventLatency = eventLatency
            self.maxSnapshotAge = maxSnapshotAge
            self.autosaveInterval = autosaveInterval
        }

        /// 스냅샷이 이 설정으로 만든 것인지 가리는 지문. 볼륨 루트는 넣지 않는다(연결·해제로 스냅샷을 버리지 않게).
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
        /// 기본 루트 인덱스의 상태. 볼륨 루트의 훑기는 `scanningVolumes`로 따로 알린다.
        public var state: State = .idle
        /// 인덱스 항목 수(루트 제외). 볼륨 루트의 항목도 센다.
        public var entryCount = 0
        /// 인덱스의 변경 번호(`FileIndex.changeCount`). 항목 수가 그대로인 변경(이름 바꾸기)도 이것으로 안다.
        public var changeCount = 0
        /// 마지막 색인에서 권한이 없어 건너뛴 폴더 수. 0보다 크면 전체 디스크 접근 권한을 안내한다.
        /// 기본 루트의 것만 센다(볼륨 루트의 거부는 `scanningVolumes`의 진행에만 나온다).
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
        /// 열기가 멈춰 아직 색인하지 못한 폴더(개인정보 보호 동의 대기 등, 처음 100개). 열리면 채우고 빠진다.
        public var blockedPaths: [String] = []
        /// 그런 폴더의 전체 수.
        public var blockedCount = 0
        /// 지금 인덱스에 든 볼륨 루트(실제 경로, 넣은 순서). 훑는 중인 것도 들어 있다. 기본 루트를 다시 색인하는 동안은 비고
        /// 끝나면 다시 훑는다.
        public var volumeRoots: [String] = []
        /// 지금 훑고 있는 볼륨 루트와 그 진행. 끝나면 빠진다.
        public var scanningVolumes: [String: IndexBuilder.Progress] = [:]

        mutating func setBlocked(_ all: [String]) {
            blockedCount = all.count
            blockedPaths = Array(all.prefix(IndexBuilder.deniedPathLimit))
        }
    }

    public let configuration: Configuration
    /// 루트를 실제 경로로 정리한 것.
    let roots: [String]
    /// 색인·갱신·저장을 차례로 하는 큐.
    let workQueue: DispatchQueue
    let searchQueue = DispatchQueue(label: "Dachsniff.QuickSearch.search", qos: .userInitiated, attributes: .concurrent)
    /// 기본 루트 전체를 이만큼(초) 훑지 않았으면 다시 색인한다. 실시간 반영에서 어긋난 것이 있어도 쌓이지 않게 한다.
    static let fullScanInterval: TimeInterval = 14 * 24 * 3600

    // 작업 큐에서만 바꾸는 상태.
    var stream: FileEventStream?
    var maintenanceTimer: DispatchSourceTimer?
    var savedChangeCount = -1
    /// 기본 루트 전체를 마지막으로 훑은 때. 모르면 nil.
    var lastFullScan: Date?
    /// 큰 범위를 다시 훑으라는 알림을 받아 잡아 둔 다시 색인.
    var pendingFullScan: DispatchWorkItem?
    /// 그런 다시 색인을 앞선 전체 색인에서 적어도 이만큼(초) 뒤에 한다.
    var fullScanSpacing: TimeInterval = 600
    /// 열기가 멈춘 폴더. 빌더와 갱신기가 같이 쓴다.
    let blocked = BlockedDirectorySet()
    /// 볼륨 루트의 요청·활성 목록과 진행 중인 훑기.
    let volumes = VolumeRootRegistry()
    /// 폴더 읽기 함수. 테스트가 멈추는 폴더를 흉내 내려고 `start()` 전에 바꾼다.
    var directoryLister: (String) -> Result<DirectoryListing, DirectoryScanner.Failure> = DirectoryScanner.list
    /// 외장 볼륨을 훑을 때 폴더 하나가 열리기를 기다리는 시간. 잠든 디스크는 첫 폴더를 여는 데 십여 초 걸리고,
    /// 작업 큐 밖에서 도는 훑기라 그동안 기다려도 된다.
    var volumeOpenTimeout: TimeInterval = 30

    private let shared = OSAllocatedUnfairLock(initialState: SharedState())

    struct SharedState {
        var index = FileIndex()
        var status = Status()
        var builder: IndexBuilder?
        var latestSearch: SearchCancellation?
        var stopping = false
        var retryBuilder: IndexBuilder?
        var updater: IndexUpdater?
        var observers: [UUID: (DispatchQueue, (Status) -> Void)] = [:]
    }

    public init(configuration: Configuration) {
        self.configuration = configuration
        roots = configuration.roots.map(CanonicalPath.resolve)
        // 압축·저장(수백 MB 복사)과 갱신을 하는 큐. utility에서는 효율 코어와 I/O 묶임 때문에 측정상 10배 느려
        // `stop()`이 늦어진다. 짧게 몰아서 하는 일이라 userInitiated로 둔다.
        workQueue = DispatchQueue(label: "Dachsniff.QuickSearch.work", qos: .userInitiated)
    }

    deinit {
        stream?.stop()
        maintenanceTimer?.cancel()
    }

    // MARK: - 상태

    /// 지금 검색에 쓰는 인덱스. 다시 색인하면 바뀐다.
    public var index: FileIndex { shared.withLock { $0.index } }

    public var status: Status {
        var (status, index) = shared.withLock { ($0.status, $0.index) }
        status.entryCount = index.count
        status.changeCount = index.changeCount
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

    var retryBuilder: IndexBuilder? { shared.withLock { $0.retryBuilder } }

    func setRetryBuilder(_ builder: IndexBuilder?) {
        shared.withLock { $0.retryBuilder = builder }
    }

    /// 작업 큐에서만 바꾸고 쓴다. `stop`이 다른 스레드에서 그 빌더를 취소할 수 있게 잠금 안에 둔다.
    var updater: IndexUpdater? {
        get { shared.withLock { $0.updater } }
        set { shared.withLock { $0.updater = newValue } }
    }

    /// `stop`이 불렸다. 그 뒤로는 다시 색인하거나 저장하지 않는다(`stop` 안의 저장 제외).
    var isStopping: Bool { shared.withLock { $0.stopping } }

    func markStopping() {
        shared.withLock { $0.stopping = true }
    }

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
