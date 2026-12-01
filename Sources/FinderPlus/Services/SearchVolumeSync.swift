import AppKit
import FinderPlusCore
import os

/// 연결된 볼륨 목록을 주는 곳. 앱은 `VolumeMonitor`, 스냅샷 시나리오는 임시 폴더로 만든 가짜 목록을 준다.
protocol VolumeListSource: AnyObject {
    var volumes: [VolumeInfo] { get }
    func observe(_ handler: @escaping ([VolumeInfo]) -> Void) -> Observation
}

extension VolumeMonitor: VolumeListSource {}

/// 퀵서치 색인에 넣을 볼륨 루트를 정해(`VolumeIndexPolicy`) 엔진과 맞춘다. `SearchIndexService`가 하나 갖는다.
///
/// - 볼륨 목록이 바뀔 때, 볼륨 색인 설정이 바뀔 때, 엔진이 바뀔 때(`attach`) 전체 목록으로 `setVolumeRoots`를 부른다.
/// - 꺼내기 직전에 `release`로 놓은 볼륨은 목록에서 빠질 때(해제됨)까지 다시 넣지 않는다. 앱의 꺼내기가 실패하면
///   `cancelRelease`로 바로, 다른 곳의 꺼내기는 실패를 알 수 없으므로 `releaseGrace`초 뒤에도 연결돼 있으면 다시 넣는다.
/// - 다른 곳(Finder, 디스크 유틸리티, `diskutil`)의 꺼내기는 `VolumeUnmountWatcher`(DiskArbitration 해제 승인)가
///   해제 직전에 알려 주면 짧게 기다려 놓는다. 반대하지는 않는다.
///
/// `release`는 아무 스레드에서나 부를 수 있다(꺼내기는 백그라운드에서, 해제 승인은 DiskArbitration 큐에서 부른다).
/// 나머지는 메인 스레드에서만 쓴다.
final class SearchVolumeSync {
    /// 다른 곳의 꺼내기가 실패했다고 보고 다시 색인하기까지 기다리는 시간.
    static let releaseGrace: TimeInterval = 30
    /// 다른 곳의 꺼내기에서 색인 작업이 볼륨을 놓기를 기다리는 시간(그동안 해제가 기다린다).
    static let externalReleaseTimeout: TimeInterval = 1

    private struct Shared {
        var engine: QuickSearchEngine?
        /// 마지막으로 엔진에 준 볼륨 루트.
        var requested: [String] = []
        /// 꺼내려고 놓은 볼륨 루트와 그 요청 번호(늦게 온 만료가 새 요청을 지우지 않게).
        var released: [String: Int] = [:]
        var releaseCount = 0
    }

    private let source: VolumeListSource?
    private let settings: SearchSettingsStore
    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    private var observation: Observation?
    /// 볼륨 루트 경로 → 볼륨 이름(사이드바와 같은 이름).
    private var names: [String: String] = [:]
    private var watcher: VolumeUnmountWatcher?
    /// DiskArbitration을 쓸 수 없을 때 대신 받는 해제 직전 알림.
    private var fallbackToken: NSObjectProtocol?

    init(source: VolumeListSource?, settings: SearchSettingsStore) {
        self.source = source
        self.settings = settings
        updateNames(source?.volumes ?? [])
        observation = source?.observe { [weak self] volumes in self?.volumesChanged(volumes) }
    }

    deinit {
        stopWatchingUnmounts()
    }

    // MARK: - 엔진과 맞추기

    /// 새 엔진에 지금 목록을 준다. 시작 전에 줘도 엔진이 기억했다가 준비되면 훑는다.
    func attach(_ engine: QuickSearchEngine) {
        shared.withLock { $0.engine = engine }
        refresh()
    }

    /// 지금 볼륨 목록과 설정으로 다시 정해 엔진에 준다. 같은 목록이면 엔진이 아무것도 하지 않는다.
    func refresh() {
        let policy = settings.volumeIndexPolicy
        let wanted = policy.roots(for: source?.volumes ?? [], isExcluded: settings.isExcluded)
        // 고르기와 주기를 잠금 안에서 한다: 다른 스레드의 `release`가 표시한 뒤에는 그 볼륨을 다시 주지 않는다.
        shared.withLock { state in
            let roots = wanted.filter { state.released[$0] == nil }
            state.requested = roots
            state.engine?.setVolumeRoots(roots)
        }
    }

    /// 마지막으로 엔진에 준 볼륨 루트(확인용).
    var requestedRoots: [String] {
        shared.withLock { $0.requested }
    }

    /// 볼륨 루트의 표시 이름. 목록에 없으면 경로의 마지막 성분.
    func displayName(forPath path: String) -> String {
        names[VolumeIndexPolicy.rootPath(path)] ?? IndexStatusText.volumeName(ofPath: path)
    }

    private func volumesChanged(_ volumes: [VolumeInfo]) {
        updateNames(volumes)
        // 해제된 볼륨은 놓은 표시를 지운다. 다시 연결되면 처음부터 색인한다.
        let mounted = Set(volumes.map(VolumeIndexPolicy.rootPath(of:)))
        shared.withLock { state in
            state.released = state.released.filter { mounted.contains($0.key) }
        }
        refresh()
    }

    private func updateNames(_ volumes: [VolumeInfo]) {
        names = Dictionary(volumes.map { (VolumeIndexPolicy.rootPath(of: $0), $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - 꺼내기

    /// 볼륨을 꺼내기 직전에 부른다. 색인에서 빼고 색인 작업이 그 볼륨을 놓기를 최대 `timeout`초 기다린다.
    /// 다 놓았으면 true(색인하지 않던 볼륨도 true). 아무 스레드에서나 부른다. 메인 스레드에서는 기다리지 않게 한다.
    @discardableResult
    func release(_ path: String, timeout: TimeInterval) -> Bool {
        let root = VolumeIndexPolicy.rootPath(path)
        let (engine, token): (QuickSearchEngine?, Int) = shared.withLock { state in
            state.releaseCount += 1
            state.released[root] = state.releaseCount
            state.requested.removeAll { $0 == root }
            return (state.engine, state.releaseCount)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseGrace) { [weak self] in
            self?.expireRelease(root, token: token)
        }
        return engine?.releaseVolumeRoot(root, timeout: timeout) ?? true
    }

    /// 꺼내기가 실패해 볼륨이 남았다. 다시 색인한다.
    func cancelRelease(_ path: String) {
        let root = VolumeIndexPolicy.rootPath(path)
        let removed = shared.withLock { $0.released.removeValue(forKey: root) != nil }
        if removed { refresh() }
    }

    private func expireRelease(_ root: String, token: Int) {
        let removed = shared.withLock { state -> Bool in
            guard state.released[root] == token else { return false }
            state.released[root] = nil
            return true
        }
        // 아직 연결돼 있으면 꺼내기가 실패한 것이다. 목록에서 빠졌으면 `refresh`가 넣지 않는다.
        if removed { refresh() }
    }

    /// 이 색인이 들고 있는(요청했거나 지금 든) 볼륨 루트인지. 아무 스레드에서나.
    private func isHolding(_ root: String) -> Bool {
        let (engine, requested) = shared.withLock { ($0.engine, $0.requested) }
        return requested.contains(root) || engine?.status.volumeRoots.contains(root) == true
    }

    // MARK: - 다른 곳의 꺼내기

    /// DiskArbitration 해제 승인을 등록한다. 등록하지 못하면 NSWorkspace의 해제 직전 알림으로 대신한다
    /// (메인 스레드에서 잠깐 기다리고, Finder처럼 NSWorkspace를 거친 꺼내기만 잡힌다).
    func startWatchingUnmounts() {
        guard watcher == nil, fallbackToken == nil else { return }
        let watcher = VolumeUnmountWatcher { [weak self] path in
            guard let self, self.isHolding(path) else { return }
            if !self.release(path, timeout: Self.externalReleaseTimeout) {
                NSLog("FinderPlus: 꺼내는 볼륨(%@)을 색인이 아직 놓지 못했습니다. 그대로 해제를 승인합니다.", path)
            }
        }
        if watcher.start() {
            self.watcher = watcher
            return
        }
        NSLog("FinderPlus: DiskArbitration 해제 승인을 등록하지 못해 해제 직전 알림으로 대신합니다.")
        let center = NSWorkspace.shared.notificationCenter
        fallbackToken = center.addObserver(forName: NSWorkspace.willUnmountNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            let root = VolumeIndexPolicy.rootPath(url.path)
            if self.isHolding(root) { self.release(root, timeout: Self.externalReleaseTimeout) }
        }
    }

    /// 해제 승인 등록을 푼다. 앱이 끝날 때 엔진을 멈추기 전에 부른다.
    func stopWatchingUnmounts() {
        watcher?.stop()
        watcher = nil
        if let fallbackToken { NSWorkspace.shared.notificationCenter.removeObserver(fallbackToken) }
        fallbackToken = nil
    }
}
