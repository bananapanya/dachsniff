import AppKit
import DachsniffCore

/// 자동 업데이트. 앱에 하나만 두고 메인 스레드에서만 쓴다.
///
/// 하루에 한 번 새 릴리스를 확인해, 있으면 백그라운드에서 내려받고 서명을 확인해 둔다(`UpdateInstaller`).
/// 준비되면 한 번 알린다. "지금 다시 열기"면 바로, 아니면 다음에 앱을 종료할 때 설치한다.
/// 자동 확인의 실패는 알리지 않는다(다음 날 다시 한다). 메뉴나 설정에서 직접 확인했을 때만 결과를 모두 알린다.
final class UpdateService: UpdateControlling {
    enum State: Equatable {
        case idle
        case checking
        case downloading(version: String)
        case ready(PreparedUpdate)
    }

    private enum Key {
        static let automatic = "automaticUpdates"
        static let lastCheck = "lastUpdateCheck"
    }

    private(set) var state = State.idle {
        didSet { if state != oldValue { onChange?() } }
    }
    /// 설정 창이 상태 문구를 갱신하려고 쓴다.
    var onChange: (() -> Void)?
    /// 파일 작업이 진행 중인지. 작업 중에는 다시 열지 않는다.
    var isBusy: () -> Bool = { false }

    private let defaults: UserDefaults
    private let client = UpdateClient(feed: UpdateClient.releaseFeed)
    private let installer = UpdateEnvironment.installer
    private var timer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var relaunchesAfterQuit = false

    init(defaults: UserDefaults = AppStorage.defaults) {
        self.defaults = defaults
        defaults.register(defaults: [Key.automatic: true])
    }

    // MARK: - 설정 화면

    var isAutomatic: Bool {
        get { defaults.bool(forKey: Key.automatic) }
        set {
            defaults.set(newValue, forKey: Key.automatic)
            if newValue { checkIfDue() }
        }
    }

    var problem: String? { UpdateEnvironment.problem }

    var canCheck: Bool {
        switch state {
        case .idle, .ready: return true
        case .checking, .downloading: return false
        }
    }

    var statusText: String {
        let current = "지금 버전 \(UpdateEnvironment.currentVersion?.description ?? "?")"
        switch state {
        case .idle: return current
        case .checking: return "\(current) · 확인하는 중…"
        case .downloading(let version): return "\(current) · \(version) 내려받는 중…"
        case .ready(let update): return "\(current) · \(update.version)을(를) 종료할 때 설치합니다."
        }
    }

    // MARK: - 자동 확인

    /// 자동 확인을 시작한다. 시작 직후의 색인과 겹치지 않게 잠시 뒤에 처음 확인한다.
    func start() {
        guard problem == nil, timer == nil else { return }
        // 앱이 몇 주씩 떠 있고 Mac이 잠들기도 하므로, 하루짜리 타이머 대신 자주 깨어 하루가 지났는지 본다.
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.checkIfDue() }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.checkIfDue() }
    }

    private func checkIfDue() {
        guard problem == nil, isAutomatic, state == .idle,
              UpdateSchedule.isDue(lastCheck: defaults.object(forKey: Key.lastCheck) as? Date, now: Date()) else { return }
        run(userInitiated: false)
    }

    // MARK: - 직접 확인

    /// 메뉴 "업데이트 확인…"과 설정의 "지금 확인". 결과를 모두 알린다.
    func checkNow() {
        if let problem {
            return showDownloadPageAlert(message: "자동으로 업데이트할 수 없습니다", detail: problem)
        }
        switch state {
        case .idle: run(userInitiated: true)
        case .ready(let update): showReady(update)
        case .checking, .downloading: break
        }
    }

    private func run(userInitiated: Bool) {
        state = .checking
        Task { @MainActor in
            do {
                let manifest = try await client.fetchManifest()
                defaults.set(Date(), forKey: Key.lastCheck)
                guard let current = UpdateEnvironment.currentVersion,
                      manifest.isUpdate(for: current, system: UpdateEnvironment.systemVersion) else {
                    state = .idle
                    if userInitiated { showUpToDate() }
                    return
                }
                state = .downloading(version: manifest.version)
                let update = try await prepare(manifest)
                state = .ready(update)
                if userInitiated { showReady(update) } else { announceWhenActive(update) }
            } catch {
                // 실패해도 확인한 것으로 쳐서 한 시간마다 되풀이하지 않는다.
                defaults.set(Date(), forKey: Key.lastCheck)
                state = .idle
                NSLog("Dachsniff: 업데이트 실패: %@", error.localizedDescription)
                if userInitiated {
                    showDownloadPageAlert(message: "업데이트하지 못했습니다", detail: error.localizedDescription)
                }
            }
        }
    }

    private func prepare(_ manifest: UpdateManifest) async throws -> PreparedUpdate {
        let installer = self.installer
        let client = self.client
        return try await Task.detached(priority: .utility) {
            try installer.reset()
            do {
                try await client.download(manifest, to: installer.archive)
                return try installer.prepare(manifest)
            } catch {
                installer.cleanUp()
                throw error
            }
        }.value
    }

    // MARK: - 설치

    /// 종료할 때(`applicationWillTerminate`) 부른다. 준비된 것이 있으면 설치하고, "지금 다시 열기"였으면 앱을 다시 연다.
    func installBeforeQuit() {
        if case .ready(let update) = state {
            do {
                try installer.install(update)
            } catch {
                NSLog("Dachsniff: 업데이트 설치 실패: %@", error.localizedDescription)
            }
        }
        if relaunchesAfterQuit { Self.relaunch(Bundle.main.bundleURL) }
    }

    private func installAndRelaunch() {
        if isBusy() {
            let alert = NSAlert()
            alert.messageText = "파일 작업이 진행 중입니다"
            alert.informativeText = "작업이 끝난 뒤 앱 메뉴의 \"업데이트 확인…\"을 다시 누르거나, 앱을 종료하면 설치됩니다."
            show(alert) { _ in }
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

    /// 다른 앱을 쓰는 중이면 Dachsniff로 돌아왔을 때 알린다.
    private func announceWhenActive(_ update: PreparedUpdate) {
        guard !NSApp.isActive else { return showReady(update) }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if let observer = self.activationObserver { NotificationCenter.default.removeObserver(observer) }
            self.activationObserver = nil
            // 창이 다시 열리는 처리가 끝난 뒤에 띄운다.
            DispatchQueue.main.async { if self.state == .ready(update) { self.showReady(update) } }
        }
    }

    private func showReady(_ update: PreparedUpdate) {
        let alert = NSAlert()
        alert.messageText = "Dachsniff \(update.version)을(를) 설치할 준비가 되었습니다"
        alert.informativeText = "지금 다시 열면 바로 설치됩니다. 열려 있던 창과 탭은 그대로 복원됩니다. 나중을 고르면 앱을 종료할 때 설치합니다."
        alert.addButton(withTitle: "지금 다시 열기")
        alert.addButton(withTitle: "나중에")
        show(alert) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.installAndRelaunch() }
        }
    }

    private func showUpToDate() {
        let alert = NSAlert()
        alert.messageText = "최신 버전입니다"
        alert.informativeText = statusText
        show(alert) { _ in }
    }

    private func showDownloadPageAlert(message: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: "확인")
        alert.addButton(withTitle: "다운로드 페이지 열기")
        show(alert) { response in
            if response == .alertSecondButtonReturn { NSWorkspace.shared.open(UpdateClient.downloadPage) }
        }
    }

    /// 앞 창에 시트로 붙인다(다른 창은 계속 쓸 수 있다). 붙일 창이 없으면 따로 띄운다.
    private func show(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        if let window, window.isVisible, window.attachedSheet == nil, !window.isSheet, !(window is NSPanel) {
            alert.beginSheetModal(for: window) { response in
                // 시트가 닫힌 뒤에 이어 간다(시트가 남아 있으면 종료가 막힌다).
                DispatchQueue.main.async { completion(response) }
            }
        } else {
            completion(alert.runModal())
        }
    }
}
