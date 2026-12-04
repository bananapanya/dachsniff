import AppKit
import DachsniffCore

/// "Finder 대신 쓰기" 안내 창. 처음 실행할 때 한 번 뜨고, 설정 > 일반에서 다시 연다.
///
/// 세 가지를 차례로 보인다. 각 줄은 지금 상태를 읽어 보이고, 바꾸는 것은 사용자가 누른 단추뿐이다.
/// 1. 기본 파일 뷰어: 앱이 직접 등록한다(시스템 설정에 해당 화면이 없다). 폴더 기본 앱은 macOS가 바꾸지 못하게 막을 수 있고,
///    그때는 "Finder에서 보기"만 Dachsniff로 온다(`DefaultFileViewerStatus.folderHandlerLocked`).
/// 2. 로그인 시 실행: 앱이 켠다. 시스템이 허용을 요구하면 로그인 항목 화면을 연다.
/// 3. 전체 디스크 접근 권한: 앱이 켤 수 없어 시스템 설정의 그 화면을 연다.
/// 시스템 설정에서 돌아오면(앱이 다시 활성화되면) 상태를 다시 읽는다.
final class SetupAssistantWindowController: NSWindowController, NSWindowDelegate {
    /// 처음 실행 때 이미 보였는지(`AppStorage.defaults`).
    static let shownKey = "SetupAssistantShown"

    private let launchAtLogin: LaunchAtLoginControlling
    private let defaultViewer: DefaultViewerControlling
    private let fullDiskAccess: FullDiskAccessControlling

    private let viewerRow = SetupStepRow(
        number: 1, title: "기본 파일 뷰어로 등록",
        detail: "다른 앱의 \"Finder에서 보기\"가 Dachsniff로 옵니다.")
    private let loginRow = SetupStepRow(
        number: 2, title: "로그인할 때 열기",
        detail: "Mac에 로그인하면 Dachsniff가 함께 열려 늘 준비되어 있습니다.")
    private let diskRow = SetupStepRow(
        number: 3, title: "전체 디스크 접근 권한",
        detail: "퀵서치가 보호된 폴더(메일, 사진 보관함 등)까지 찾습니다. 시스템 설정 목록에서 Dachsniff를 켜세요.")
    private var openedDiskSettings = false
    private var isChangingViewer = false
    private var activeObserver: NSObjectProtocol?

    init(environment: SettingsEnvironment) {
        launchAtLogin = environment.launchAtLogin
        defaultViewer = environment.defaultViewer
        fullDiskAccess = environment.fullDiskAccess
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 400),
            styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Finder 대신 쓰기"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.contentView = makeContent()
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)

        viewerRow.button.target = self
        viewerRow.button.action = #selector(registerViewer(_:))
        loginRow.button.target = self
        loginRow.button.action = #selector(changeLogin(_:))
        diskRow.button.target = self
        diskRow.button.action = #selector(openDiskSettings(_:))

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
    }

    /// 창을 보이고 앞으로 가져온다.
    func show() {
        refresh()
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refresh()
    }

    // MARK: - 뷰 구성

    private func makeContent() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let heading = NSTextField(labelWithString: "Dachsniff를 Finder 대신 쓰기")
        heading.font = .systemFont(ofSize: 18, weight: .semibold)
        let intro = SettingsUI.note("세 가지를 켜 두면 다른 앱의 \"Finder에서 보기\"가 Dachsniff로 오고, 로그인하면 바로 준비되어 있습니다. 나중에 설정 > 일반에서 이 창을 다시 열 수 있습니다.")
        intro.preferredMaxLayoutWidth = 400
        let headerText = NSStackView(views: [heading, intro])
        headerText.orientation = .vertical
        headerText.alignment = .leading
        headerText.spacing = 4
        let header = NSStackView(views: [icon, headerText])
        header.alignment = .centerY
        header.spacing = 14

        let footnote = SettingsUI.note("데스크탑 아이콘, Dock의 Finder 아이콘, Finder를 직접 부르는 일부 앱은 macOS 제약으로 계속 Finder가 맡습니다. Finder는 끌 수 없습니다.")
        footnote.preferredMaxLayoutWidth = 500

        let closeButton = NSButton(title: "완료", target: self, action: #selector(finish(_:)))
        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\r"
        let footer = NSStackView(views: [NSView(), closeButton])
        footer.distribution = .fill

        let stack = NSStackView(views: [
            header, separator(), viewerRow, separator(), loginRow, separator(), diskRow, separator(), footnote, footer,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.setCustomSpacing(18, after: header)
        // 단추가 숨어도 줄과 구분선 너비가 그대로이게 너비를 고정한다(창 너비 560 - 안쪽 여백 28 × 2).
        stack.widthAnchor.constraint(equalToConstant: 504).isActive = true
        for view in stack.arrangedSubviews where view !== header && view !== footnote {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return SettingsUI.container(stack, width: 560)
    }

    private func separator() -> NSView {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    // MARK: - 표시

    func refresh() {
        refreshViewer()
        refreshLogin()
        refreshDisk()
    }

    private func refreshViewer() {
        let status = defaultViewer.status
        if status.isRegistered && !status.isFolderHandler {
            viewerRow.show(done: true, status: "등록됨. \"Finder에서 보기\"가 Dachsniff로 옵니다. 폴더의 기본 앱은 macOS가 바꾸지 못하게 막아 두어, 다른 앱이 폴더를 열면 계속 Finder가 엽니다.", button: nil)
        } else if status.isRegistered {
            viewerRow.show(done: true, status: "등록됨. 폴더 열기와 \"Finder에서 보기\"가 Dachsniff로 옵니다.", button: nil)
        } else {
            let viewer = status.fileViewerBundleID.map(SettingsUI.appName(forBundleID:)) ?? "Finder"
            let note = status.isPartial ? "일부만 등록되어 있습니다." : "지금은 \(viewer)이(가) \"Finder에서 보기\"를 받습니다."
            viewerRow.show(done: false, status: note + " 누르면 바로 바뀝니다.",
                           button: status.isPartial ? "다시 등록" : "등록")
            viewerRow.button.isEnabled = !isChangingViewer
        }
    }

    private func refreshLogin() {
        let status = launchAtLogin.status
        let problem = launchAtLogin.environmentProblem
        switch status {
        case .enabled:
            loginRow.show(done: true, status: "켜져 있습니다.", button: nil)
        case .requiresApproval:
            loginRow.show(done: false, status: "시스템 설정 > 일반 > 로그인 항목에서 Dachsniff를 허용해야 합니다.", button: "로그인 항목 열기")
        case .disabled, .unavailable:
            loginRow.show(done: false, status: problem ?? "꺼져 있습니다.", button: "켜기")
            loginRow.button.isEnabled = status != .unavailable || problem == nil
        }
    }

    private func refreshDisk() {
        if fullDiskAccess.isGranted {
            diskRow.show(done: true, status: "허용되어 있습니다.", button: nil)
        } else if openedDiskSettings {
            diskRow.show(done: false, status: "목록에서 Dachsniff를 켠 뒤 돌아오세요. 켰는데도 그대로면 Dachsniff를 종료(⌘Q)하고 다시 여세요. 목록에 없으면 + 단추로 응용 프로그램 폴더의 Dachsniff를 추가합니다.",
                         button: "시스템 설정 다시 열기")
        } else {
            diskRow.show(done: false, status: "허용되어 있지 않습니다. 앱이 켤 수 없어 시스템 설정의 그 화면을 엽니다.", button: "시스템 설정 열기")
        }
    }

    // MARK: - 동작

    @objc private func registerViewer(_ sender: Any?) {
        isChangingViewer = true
        refreshViewer()
        Task { @MainActor in
            do {
                try await defaultViewer.register()
            } catch {
                SettingsUI.showError(error, in: window)
            }
            isChangingViewer = false
            refreshViewer()
        }
    }

    @objc private func changeLogin(_ sender: Any?) {
        if launchAtLogin.status == .requiresApproval {
            launchAtLogin.openSystemSettings()
            return
        }
        do {
            try launchAtLogin.enable()
        } catch {
            SettingsUI.showError(error, in: window)
        }
        // 켜자마자 허용을 요구하면 바로 그 화면을 연다.
        if launchAtLogin.status == .requiresApproval { launchAtLogin.openSystemSettings() }
        refreshLogin()
    }

    @objc private func openDiskSettings(_ sender: Any?) {
        openedDiskSettings = true
        fullDiskAccess.openSystemSettings()
        refreshDisk()
    }

    @objc private func finish(_ sender: Any?) {
        close()
    }
}

/// 안내 창의 한 줄: 번호(끝나면 체크), 제목, 설명, 지금 상태, 단추.
final class SetupStepRow: NSStackView {
    let button = NSButton(title: "", target: nil, action: nil)
    private let badge = NSImageView()
    private let number: Int
    private let statusLabel = SettingsUI.note("")

    init(number: Int, title: String, detail: String) {
        self.number = number
        super.init(frame: .zero)
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let detailLabel = NSTextField(wrappingLabelWithString: detail)
        detailLabel.preferredMaxLayoutWidth = 330
        statusLabel.preferredMaxLayoutWidth = 330
        let text = NSStackView(views: [titleLabel, detailLabel, statusLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)

        badge.symbolConfiguration = .init(pointSize: 22, weight: .regular)
        badge.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.bezelStyle = .rounded
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)

        orientation = .horizontal
        alignment = .top
        spacing = 12
        setViews([badge, text, NSView(), button], in: .leading)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// - Parameter button: 단추 제목. nil이면 단추를 숨긴다.
    func show(done: Bool, status: String, button title: String?) {
        let symbol = done ? "checkmark.circle.fill" : "\(number).circle"
        badge.image = NSImage(systemSymbolName: symbol, accessibilityDescription: done ? "완료" : "\(number)단계")
        badge.contentTintColor = done ? .systemGreen : .secondaryLabelColor
        statusLabel.stringValue = status
        statusLabel.textColor = done ? .systemGreen : .secondaryLabelColor
        button.isHidden = title == nil
        button.isEnabled = true
        if let title { button.title = title }
    }
}
