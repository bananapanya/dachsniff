import AppKit
import DachsniffCore

/// 자동 확인 중 직접 확인을 눌러도 같은 요청의 진행 상황과 결과를 보여 준다.
/// 상태는 메인 스레드에서 바꾸고 다운로드와 압축 해제, 검증은 백그라운드에서 한다.
final class UpdateService: UpdateControlling {
    enum State: Equatable {
        case idle
        case checking
        case downloading(String)
        case verifying(String)
        case current(String)
        case newerInstalled(String)
        case requiresSystem(version: String, minimum: String)
        case manual(String)
        case ready(PreparedUpdate)
        case failed(String)

        var isWorking: Bool {
            switch self {
            case .checking, .downloading, .verifying: return true
            default: return false
            }
        }
    }

    private enum Key {
        static let automatic = "automaticUpdates"
        static let installFailure = "updateInstallFailure"
    }

    private(set) var state = State.idle {
        didSet {
            if state != oldValue {
                if state.badge != oldValue.badge { onBadgeChange?(state.badge) }
                onChange?()
                refreshPanel()
            }
        }
    }
    var onChange: (() -> Void)?
    /// 일반 설정의 표시 여부와 별개로 탐색 창 전체에 전달한다.
    var onBadgeChange: ((UpdateBadge?) -> Void)?
    var isBusy: () -> Bool = { false }

    private let defaults: UserDefaults
    let schedule: UpdateSchedule
    private let client = UpdateClient(feed: UpdateClient.releaseFeed)
    private let installer = UpdateEnvironment.installer
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var announceOnActivation = false
    private var requestedByUser = false
    private var relaunchesAfterQuit = false
    private var panel: UpdatePanel?

    init(defaults: UserDefaults = AppStorage.defaults) {
        self.defaults = defaults
        schedule = UpdateSchedule(defaults: defaults)
        defaults.register(defaults: [Key.automatic: true])
    }

    deinit {
        timer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    var isAutomatic: Bool {
        get { defaults.bool(forKey: Key.automatic) }
        set {
            guard isAutomatic != newValue else { return }
            defaults.set(newValue, forKey: Key.automatic)
            let previous = state
            if newValue {
                checkIfDue()
            } else {
                timer?.invalidate()
                announceOnActivation = false
            }
            if previous == state {
                onChange?()
                refreshPanel()
            }
        }
    }

    var problem: String? { UpdateEnvironment.problem }

    // MARK: - 자동 확인

    func start() {
        guard problem == nil, wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.checkIfDue() }
        if let failure = defaults.string(forKey: Key.installFailure) {
            defaults.removeObject(forKey: Key.installFailure)
            state = .failed(failure)
            announceWhenActive()
        } else if schedule.lastFailure != nil {
            state = .failed("지난번에 업데이트를 확인하지 못했습니다.")
        }
        // 시작 직후의 색인과 겹치지 않게 잠시 기다린다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.checkIfDue() }
    }

    func applicationDidBecomeActive() {
        guard wakeObserver != nil else { return }
        if announceOnActivation { showPanel() }
        if timer?.isValid == true, schedule.delay(now: Date()) == 0 { checkIfDue() }
    }

    private func scheduleCheck(after delay: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.checkIfDue() }
        timer.tolerance = min(delay * 0.05, 60)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func checkIfDue() {
        guard isAutomatic, problem == nil, !state.isWorking else { return }
        if case .ready = state { return }
        let delay = schedule.delay(now: Date())
        if delay > 0 { scheduleCheck(after: delay) }
        else { run() }
    }

    // MARK: - 직접 확인

    /// 탭 막대에서 진행 중이거나 이미 확인한 버전을 열 때는 서버에 다시 요청하지 않는다.
    func showStatus() {
        guard state.badge != nil else { return }
        requestedByUser = true
        showPanel()
    }

    /// 자동 확인 중에 눌러도 같은 창에서 진행 상황과 결과를 볼 수 있다.
    func checkNow() {
        if case .ready = state { return showPanel() }
        if UpdateEnvironment.currentVersion == nil {
            NSWorkspace.shared.open(UpdateClient.downloadPage)
            return
        }
        if !state.isWorking { run() }
        requestedByUser = true
        showPanel()
    }

    private func run() {
        guard let current = UpdateEnvironment.currentVersion else { return }
        timer?.invalidate()
        requestedByUser = false
        state = .checking
        Task { @MainActor in
            do {
                let manifest = try await client.fetchManifest()
                switch manifest.availability(for: current, system: UpdateEnvironment.systemVersion) {
                case .upToDate:
                    finish(.current(manifest.version))
                case .newerInstalled:
                    finish(.newerInstalled(manifest.version))
                case .requiresSystem(let minimum):
                    finish(.requiresSystem(version: manifest.version, minimum: minimum))
                case .available:
                    // 설치 조건을 충족하지 못하는 사본도 직접 확인하면 버전 비교까지는 보여 준다.
                    guard problem == nil else {
                        state = .manual(manifest.version)
                        return
                    }
                    schedule.markPending()
                    guard isAutomatic || requestedByUser else {
                        state = .idle
                        return
                    }
                    state = .downloading(manifest.version)
                    let update = try await prepare(manifest)
                    state = .ready(update)
                    NSApp.dockTile.badgeLabel = "↑"
                    if isAutomatic && !requestedByUser { announceWhenActive() }
                }
            } catch {
                NSLog("Dachsniff: 업데이트 실패: %@", error.localizedDescription)
                if problem == nil { schedule.failed(at: Date()) }
                state = .failed(failureDetail(error))
            }
            checkIfDue()
        }
    }

    private func failureDetail(_ error: Error) -> String {
        let stage: String
        switch state {
        case .downloading(let version): stage = "버전 \(version) 다운로드 실패"
        case .verifying(let version): stage = "버전 \(version) 검증 실패"
        default: stage = "새 버전 확인 실패"
        }
        let reason: String
        switch (error as? URLError)?.code {
        case .notConnectedToInternet: reason = "인터넷에 연결되어 있지 않습니다."
        case .timedOut: reason = "서버 응답 시간이 초과되었습니다."
        default: reason = error.localizedDescription
        }
        return "\(stage)\n\(reason)"
    }

    private func finish(_ result: State) {
        if problem == nil { schedule.succeeded(at: Date()) }
        state = result
    }

    private func prepare(_ manifest: UpdateManifest) async throws -> PreparedUpdate {
        let installer = self.installer
        let client = self.client
        return try await Task.detached(priority: .utility) {
            try installer.reset()
            do {
                try await client.download(manifest, to: installer.archive)
                await MainActor.run { self.state = .verifying(manifest.version) }
                return try installer.prepare(manifest)
            } catch {
                installer.cleanUp()
                throw error
            }
        }.value
    }

    // MARK: - 설치

    func installBeforeQuit() {
        guard case .ready(let update) = state, problem == nil, isAutomatic || relaunchesAfterQuit else { return }
        do {
            try installer.install(update)
            schedule.succeeded(at: Date())
        } catch {
            NSLog("Dachsniff: 업데이트 설치 실패: %@", error.localizedDescription)
            schedule.failed(at: Date())
            defaults.set("Dachsniff \(update.version) 설치 실패\n\(error.localizedDescription)", forKey: Key.installFailure)
        }
        if relaunchesAfterQuit { Self.relaunch(Bundle.main.bundleURL) }
    }

    private func installAndRelaunch() {
        guard case .ready = state, problem == nil else { return }
        if isBusy() {
            let alert = NSAlert()
            alert.messageText = "파일 작업이 진행 중입니다"
            alert.informativeText = "파일 작업이 끝난 뒤 ‘지금 설치하고 다시 열기’를 누르세요."
            if let panel { alert.beginSheetModal(for: panel.window) }
            return
        }
        relaunchesAfterQuit = true
        NSApp.terminate(nil)
    }

    /// 이 프로세스가 끝나기를 기다렸다가 앱을 연다.
    static func relaunch(_ app: URL) {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = [
            "-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.1; done; exec /usr/bin/open \"$2\"",
            "sh", String(ProcessInfo.processInfo.processIdentifier), app.path,
        ]
        try? shell.run()
    }

    // MARK: - 알림

    private func announceWhenActive() {
        if NSApp.isActive { showPanel() }
        else { announceOnActivation = true }
    }

    private func showPanel() {
        announceOnActivation = false
        if panel == nil {
            panel = UpdatePanel(onRetry: { [weak self] in self?.checkNow() },
                                onInstall: { [weak self] in self?.installAndRelaunch() })
        }
        panel?.update(self)
        panel?.show()
    }

    private func refreshPanel() {
        if panel?.window.isVisible == true { panel?.update(self) }
    }

    #if DEBUG
    /// 서버와 설치기를 실행하지 않고 탐색 창과 패널에 같은 상태를 보낸다.
    func previewState(_ preview: State) {
        guard DebugSnapshot.isActive else { return }
        state = preview
    }
    #endif
}
