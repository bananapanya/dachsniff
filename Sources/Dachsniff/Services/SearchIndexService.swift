import Foundation
import DachsniffCore

/// 앱 전체에서 하나만 두는 퀵서치 색인. `QuickSearchEngine` 하나를 갖고 설정·시작·저장·재색인을 맡는다.
///
/// - 루트는 기본 `/`다. 엔진은 볼륨을 건너가지 않으므로 외장·네트워크 볼륨은 볼륨 루트로 따로 더한다
///   (`SearchVolumeSync`, `SearchIndexService+Volumes.swift`). 엔진을 바꾸면 새 엔진에도 지금 목록을 준다.
/// - 제외 폴더는 엔진 기본값에 사용자가 추가한 폴더(`SearchSettingsStore`, 설정 창의 검색 탭과 같은 저장소)를 더한 것이다.
///   4단계의 따로 된 저장 키(`searchIndexExcludedFolders`)에 있던 폴더는 처음 만들 때 이 저장소로 옮긴다.
/// - 전체 디스크 접근 권한이 없으면 열 때 권한을 묻는 폴더(`IndexExclusions.promptingPaths`)도 뺀다. 권한이 생기면 다시 색인한다.
/// - 스냅샷 모드(`DebugSnapshot.isActive`)에서는 실제 디스크를 색인하지 않는다. 시나리오가 준 `roots`(임시 폴더),
///   없으면 `DebugSnapshot.startURL`(없으면 빈 임시 폴더)만 색인하고 스냅샷 파일을 읽지도 쓰지도 않는다.
///   실제 볼륨(`VolumeMonitor`)은 받지 않고, 시나리오가 준 가짜 볼륨 목록(임시 폴더)만 색인한다.
///
/// 메인 스레드에서만 쓴다. 엔진을 바꾸는(재색인, 제외 폴더 변경) 동안에도 옛 엔진으로 검색할 수 있다.
final class SearchIndexService {
    typealias Status = QuickSearchEngine.Status

    /// 지금 쓰는 엔진. 재색인하거나 제외 폴더를 바꾸면 새 엔진으로 바뀐다(검색은 `searchLatest`를 쓴다).
    private(set) var engine: QuickSearchEngine
    /// 마지막으로 알린 상태.
    private(set) var status: Status

    /// 4단계에서 제외 폴더를 따로 두던 UserDefaults 키. 이제는 `SearchSettingsStore`로 옮기고 지운다.
    static let legacyExclusionsKey = "searchIndexExcludedFolders"

    let settings: SearchSettingsStore
    /// 볼륨 루트 맞추기. 볼륨 쪽 동작은 `SearchIndexService+Volumes.swift`.
    let volumeSync: SearchVolumeSync
    private let roots: [String]
    private let snapshotURL: URL?
    private let fullDiskAccess: FullDiskAccessControlling
    /// 지금 엔진의 제외 폴더를 정할 때 전체 디스크 접근 권한이 있었는지.
    private var hadFullDiskAccess: Bool
    private let observers = ObserverList<Status>()
    private var engineObservation: Observation?
    private var pendingStart: DispatchWorkItem?
    private var wantsRunning = false
    /// 엔진 교체 요청 번호. 교체가 겹치면 마지막 요청만 새 엔진을 만든다.
    private var generation = 0
    private let lifecycleQueue = DispatchQueue(label: "Dachsniff.SearchIndexService", qos: .utility)
    /// 색인하는 동안 잡는 활동. 앱이 뒤에 있거나 창이 없어도 App Nap이 색인을 늦추지 않게 한다.
    private var indexingActivity: NSObjectProtocol?
    /// 개발용 측정에서 App Nap 영향을 비교하려고 끌 수 있다.
    var holdsActivityWhileIndexing = true

    /// 색인으로 센 폴더 크기. 처음 색인(또는 스냅샷 읽기)이 끝난 뒤에만 준다. 그 뒤 변경 재생(`catchingUp`)은
    /// 바쁜 디스크에서 몇 분 걸리지만 그동안의 색인도 거의 맞으므로 기다리지 않는다. 엔진이 바뀌면 새 색인의 표로 바꾼다.
    private(set) lazy var folderSizes = FolderSizeService { [weak self] in
        guard let self else { return nil }
        switch self.status.state {
        case .ready, .catchingUp: return self.engine.index
        case .idle, .loading, .building, .stopped: return nil
        }
    }

    /// - Parameters:
    ///   - roots: 색인할 폴더. nil이면 `/`(스냅샷 모드에서는 시작 폴더나 빈 임시 폴더).
    ///   - snapshotURL: 인덱스 스냅샷 위치. 스냅샷 모드에서는 무시한다(쓰지 않는다).
    ///   - volumes: 연결된 볼륨 목록. nil이면 볼륨을 색인하지 않는다. 스냅샷 모드에서는 `VolumeMonitor`를 무시한다.
    init(
        settings: SearchSettingsStore = SearchSettingsStore(defaults: AppStorage.defaults),
        roots: [String]? = nil,
        snapshotURL: URL? = AppStorage.fileURL("index.snapshot"),
        volumes: VolumeListSource? = nil,
        fullDiskAccess: FullDiskAccessControlling = FullDiskAccessService()
    ) {
        settings.migrateLegacyFolders(fromKey: Self.legacyExclusionsKey)
        self.settings = settings
        let realVolumes = DebugSnapshot.isActive && volumes is VolumeMonitor
        volumeSync = SearchVolumeSync(source: realVolumes ? nil : volumes, settings: settings)
        if DebugSnapshot.isActive {
            self.roots = roots ?? [Self.debugRoot()]
            self.snapshotURL = nil
        } else {
            self.roots = roots ?? ["/"]
            self.snapshotURL = snapshotURL
        }
        self.fullDiskAccess = fullDiskAccess
        hadFullDiskAccess = DebugSnapshot.isActive || fullDiskAccess.isGranted
        let engine = QuickSearchEngine(configuration: Self.configuration(
            roots: self.roots, userExclusions: Self.paths(settings.excludedFolders), snapshotURL: self.snapshotURL,
            skipsPromptingFolders: !hadFullDiskAccess
        ))
        self.engine = engine
        status = engine.status
        bindStatus()
        volumeSync.attach(engine)
    }

    // MARK: - 시작과 끝

    /// `delay`초 뒤 백그라운드에서 색인을 시작한다(스냅샷이 있으면 읽고 변경분만 재생). 여러 번 불러도 한 번만 시작한다.
    func start(after delay: TimeInterval = 2) {
        wantsRunning = true
        guard pendingStart == nil else { return }
        // 다른 곳(Finder 등)의 꺼내기를 막지 않도록 해제 직전에 볼륨을 놓는다. 스냅샷 모드는 시스템과 엮이지 않는다.
        if !DebugSnapshot.isActive { volumeSync.startWatchingUnmounts() }
        // 시작 지연 타이머부터 App Nap에 밀리지 않도록 지금 잡는다. 준비되거나 멈추면 놓는다.
        beginIndexingActivity()
        let work = DispatchWorkItem { [weak self] in self?.engine.start() }
        pendingStart = work
        folderSizes.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// 감시를 멈추고 스냅샷을 저장한다. 저장이 끝날 때까지 기다리므로 `applicationWillTerminate`에서 부른다.
    func stop() {
        wantsRunning = false
        pendingStart?.cancel()
        pendingStart = nil
        volumeSync.stopWatchingUnmounts()
        folderSizes.stop()
        engine.stop(saveSnapshot: snapshotURL != nil)
        endIndexingActivity()
    }

    /// 스냅샷을 버리고 처음부터 다시 색인한다. 새 색인이 끝날 때까지는 지금까지 찾은 항목만 검색된다.
    func rebuild() {
        replaceEngine(deletingSnapshot: true)
    }

    /// 전체 디스크 접근 권한이 새로 생겼으면 빼 두었던 폴더까지 다시 색인한다. 앱이 활성화될 때 부른다.
    /// 권한이 사라진 쪽은 보지 않는다(시스템이 앱을 다시 켜게 하고, 그때 새로 정한다).
    func refreshFullDiskAccess() {
        guard wantsRunning, !hadFullDiskAccess, fullDiskAccess.isGranted else { return }
        hadFullDiskAccess = true
        replaceEngine(deletingSnapshot: true)
    }

    // MARK: - 상태

    /// 상태가 바뀔 때마다 메인 스레드에서 알린다. 등록하자마자 현재 상태를 한 번 보낸다.
    /// 엔진이 바뀌어도 구독은 이어진다.
    func observeStatus(_ handler: @escaping (Status) -> Void) -> Observation {
        let observation = observers.add(handler)
        handler(status)
        return observation
    }

    // MARK: - 검색

    /// 입력할 때마다 부른다. 앞 검색은 취소되고 그 완료는 불리지 않는다. 결과는 메인 스레드에서 준다.
    @discardableResult
    func searchLatest(_ query: SearchQuery, completion: @escaping (SearchPage) -> Void) -> SearchCancellation {
        engine.searchLatest(query, on: .main, completion: completion)
    }

    /// 다른 검색을 취소하지 않는 검색. 칸 안 검색처럼 여러 곳이 동시에 물을 때 쓴다
    /// (`searchLatest`는 엔진 하나에 "마지막 검색"이 하나라 퀵서치 창과 칸들이 서로 취소한다).
    /// 결과는 메인 스레드에서 준다. 돌려준 취소 표시로 멈추면 완료는 불리지 않는다.
    @discardableResult
    func search(_ query: SearchQuery, completion: @escaping (SearchPage) -> Void) -> SearchCancellation {
        let cancellation = SearchCancellation()
        let engine = self.engine
        DispatchQueue.global(qos: .userInitiated).async {
            guard let page = try? engine.search(query, cancellation: cancellation) else { return }
            DispatchQueue.main.async {
                if !cancellation.isCancelled { completion(page) }
            }
        }
        return cancellation
    }

    // MARK: - 제외 폴더

    /// 사용자가 추가한 제외 폴더(엔진 기본 제외는 빠져 있다).
    var excludedFolders: [URL] {
        settings.excludedFolders
    }

    /// 엔진이 기본으로 빼는 경로(설정 화면에서 보여 주기용).
    var defaultExcludedPaths: [String] {
        IndexExclusions.default.paths.sorted()
    }

    /// 폴더를 제외 목록에 넣고 다시 색인한다. 이미 제외된 폴더(또는 그 안)면 아무 일도 하지 않고 false.
    /// 엔진이 비교하는 실제 경로(심볼릭 링크를 푼 형태)로 저장한다.
    @discardableResult
    func addExcludedFolder(_ url: URL) -> Bool {
        let canonical = URL(fileURLWithPath: Self.canonicalPath(url), isDirectory: true)
        guard settings.addExcludedFolder(canonical) else { return false }
        replaceEngine(deletingSnapshot: true)
        return true
    }

    /// 폴더를 제외 목록에서 빼고 다시 색인한다. 없으면 아무 일도 하지 않는다.
    func removeExcludedFolder(_ url: URL) {
        let before = settings.excludedFolders
        settings.removeExcludedFolder(url)
        settings.removeExcludedFolder(URL(fileURLWithPath: Self.canonicalPath(url), isDirectory: true))
        guard settings.excludedFolders != before else { return }
        replaceEngine(deletingSnapshot: true)
    }

    // MARK: - 엔진

    /// 옛 엔진을 백그라운드에서 멈춘 뒤(저장하지 않음) 새 설정으로 엔진을 만든다.
    /// 옛 엔진이 완전히 멈춘 뒤에 스냅샷을 지우므로, 옛 엔진의 자동 저장이 새 엔진에 섞이지 않는다.
    private func replaceEngine(deletingSnapshot: Bool) {
        generation += 1
        let requested = generation
        let old = engine
        let snapshotURL = self.snapshotURL
        lifecycleQueue.async { [weak self] in
            old.stop(saveSnapshot: false)
            if deletingSnapshot, let snapshotURL {
                try? FileManager.default.removeItem(at: snapshotURL)
            }
            DispatchQueue.main.async {
                guard let self, requested == self.generation else { return }
                self.engine = QuickSearchEngine(configuration: Self.configuration(
                    roots: self.roots, userExclusions: Self.paths(self.settings.excludedFolders), snapshotURL: snapshotURL,
                    skipsPromptingFolders: !self.hadFullDiskAccess
                ))
                self.bindStatus()
                // 볼륨 루트는 엔진마다 따로다. 새 엔진에도 지금 목록을 준다(시작 전에 줘도 준비되면 훑는다).
                self.volumeSync.attach(self.engine)
                if self.wantsRunning { self.engine.start() }
            }
        }
    }

    private func bindStatus() {
        engineObservation = engine.observeStatus(on: .main) { [weak self] status in
            guard let self else { return }
            self.status = status
            self.updateIndexingActivity(for: status.state)
            // 준비되자마자 폴더 크기를 알린다(다음 확인 주기까지 기다리지 않게).
            if status.state == .ready || status.state == .catchingUp { self.folderSizes.checkSoon() }
            self.observers.notify(status)
        }
    }

    // MARK: - App Nap

    private func updateIndexingActivity(for state: QuickSearchEngine.State) {
        switch state {
        case .loading, .building, .catchingUp: beginIndexingActivity()
        case .ready, .stopped: endIndexingActivity()
        case .idle: break
        }
    }

    private func beginIndexingActivity() {
        guard holdsActivityWhileIndexing, indexingActivity == nil else { return }
        indexingActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "퀵서치 색인"
        )
    }

    private func endIndexingActivity() {
        guard let activity = indexingActivity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        indexingActivity = nil
    }

    private static func configuration(
        roots: [String], userExclusions: [String], snapshotURL: URL?, skipsPromptingFolders: Bool
    ) -> QuickSearchEngine.Configuration {
        var exclusions = IndexExclusions.default
        exclusions.paths.formUnion(userExclusions)
        if skipsPromptingFolders {
            exclusions.paths.formUnion(IndexExclusions.promptingPaths(home: NSHomeDirectory()))
        }
        return QuickSearchEngine.Configuration(roots: roots, exclusions: exclusions, snapshotURL: snapshotURL)
    }

    // MARK: - 경로

    private static func paths(_ folders: [URL]) -> [String] {
        folders.map(\.path)
    }

    /// 스냅샷 모드에서 색인할 폴더. 시작 폴더가 없으면 비어 있는 임시 폴더.
    private static func debugRoot() -> String {
        if let start = DebugSnapshot.startURL { return start.path }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("DachsniffSnapshotIndex-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        return temp.path
    }

    /// 엔진이 비교하는 형태의 경로(심볼릭 링크를 풀고 디스크의 대소문자대로). 열 수 없으면 `realpath`, 그것도 안 되면 그대로.
    static func canonicalPath(_ url: URL) -> String {
        let path = url.standardizedFileURL.path
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        if fd >= 0 {
            defer { close(fd) }
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            if fcntl(fd, F_GETPATH, &buffer) == 0 { return String(cString: buffer) }
        }
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
