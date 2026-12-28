import AppKit
import DachsniffCore

/// 초기 설정 창. 처음 실행할 때 한 번 뜨고, 설정 > 일반에서 다시 연다.
///
/// 세 가지를 보인다. 각 줄은 지금 상태를 읽어 보이고, 바꾸는 것은 사용자가 누른 단추뿐이다.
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
        title: "기본 파일 뷰어로 등록",
        detail: "다른 앱에서 ‘Finder에서 보기’를 선택하면 해당 폴더가 Dachsniff에서 열립니다.")
    private let loginRow = SetupStepRow(
        title: "로그인 시 실행",
        detail: "Mac에 로그인하면 Dachsniff가 자동으로 열립니다.")
    private let diskRow = SetupStepRow(
        title: "전체 디스크 접근 권한",
        detail: "메일처럼 보호된 폴더도 빠른 검색에서 찾습니다.")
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
        window.title = "초기 설정"
        window.isReleasedWhenClosed = false
        // 제목 줄도 본문과 같은 바탕으로 보이게 한다.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.surface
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

        let heading = NSTextField(labelWithString: "Dachsniff 설정")
        heading.font = .systemFont(ofSize: 18, weight: .semibold)
        let intro = SettingsUI.note("필요한 항목만 선택하세요. 이 창은 설정 > 일반 > 초기 설정에서 다시 열 수 있습니다.")
        intro.preferredMaxLayoutWidth = 400
        let headerText = NSStackView(views: [heading, intro])
        headerText.orientation = .vertical
        headerText.alignment = .leading
        headerText.spacing = 4
        let header = NSStackView(views: [icon, headerText])
        header.alignment = .centerY
        header.spacing = 14

        let footnote = SettingsUI.note("데스크탑 아이콘은 Finder가 관리합니다. 일부 앱에서는 계속 Finder가 열립니다.")
        footnote.preferredMaxLayoutWidth = 500

        let closeButton = NSButton(title: "완료", target: self, action: #selector(finish(_:)))
        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\r"
        let footer = NSStackView(views: [NSView(), closeButton])
        footer.distribution = .fill

        let steps = SettingsUI.section([viewerRow, loginRow, diskRow], spacing: 20, width: 504)
        for row in steps.arrangedSubviews {
            row.widthAnchor.constraint(equalTo: steps.widthAnchor, constant: -2 * SettingsUI.sectionInset).isActive = true
        }
        let stack = NSStackView(views: [header, steps, footnote, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.setCustomSpacing(18, after: header)
        footer.widthAnchor.constraint(equalTo: steps.widthAnchor).isActive = true
        return SettingsUI.container(stack, width: 560)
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
            viewerRow.show(done: true, status: "등록됨 · 폴더를 여는 기본 앱은 그대로 유지됩니다.", button: nil)
        } else if status.isRegistered {
            viewerRow.show(done: true, status: "등록됨 · 폴더도 Dachsniff에서 열립니다.", button: nil)
        } else {
            let viewer = status.fileViewerBundleID.map(SettingsUI.appName(forBundleID:)) ?? "Finder"
            let note = status.isPartial ? "일부 설정만 적용됐습니다." : "현재 파일 뷰어 · \(viewer)"
            viewerRow.show(done: false, status: note,
                           button: status.isPartial ? "다시 등록" : "등록")
            viewerRow.button.isEnabled = !isChangingViewer
        }
    }

    private func refreshLogin() {
        let status = launchAtLogin.status
        let problem = launchAtLogin.environmentProblem
        switch status {
        case .enabled:
            loginRow.show(done: true, status: "켬", button: nil)
        case .requiresApproval:
            loginRow.show(done: false, status: "시스템 설정 > 일반 > 로그인 항목에서 Dachsniff를 허용하세요.", button: "로그인 항목 열기")
        case .disabled, .unavailable:
            loginRow.show(done: false, status: problem ?? "끔", button: "켜기")
            loginRow.button.isEnabled = status != .unavailable || problem == nil
        }
    }

    private func refreshDisk() {
        if fullDiskAccess.isGranted {
            diskRow.show(done: true, status: "허용됨", button: nil)
        } else if openedDiskSettings {
            diskRow.show(done: false, status: Self.diskInstructions,
                         button: "시스템 설정 다시 열기")
        } else {
            diskRow.show(done: false, status: "시스템 설정에서 Dachsniff를 허용하세요.", button: "시스템 설정 열기")
        }
    }

    /// 시스템 설정이 전체 디스크 접근 권한 화면까지 바로 열리지 않을 수 있어(macOS 27.3) 찾아갈 곳부터 적는다.
    private static var diskInstructions: String {
        let steps = "개인정보 보호 및 보안 > 전체 디스크 접근 권한에서 Dachsniff를 허용하세요. 목록에 없으면 + 버튼으로 추가하세요."
        let scope = FullDiskAccessService.allowsFolderGrants ? " 일부 폴더만 허용하면 나머지 보호된 폴더는 검색되지 않습니다." : ""
        return steps + scope + " 허용한 뒤에도 상태가 바뀌지 않으면 앱을 다시 여세요."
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

/// 안내 창의 한 줄: 제목, 설명, 지금 상태, 단추. 순서 없이 필요한 것만 고르므로 번호를 붙이지 않는다.
final class SetupStepRow: NSStackView {
    let button = NSButton(title: "", target: nil, action: nil)
    private let checkmark = NSImageView()
    private let statusLabel = SettingsUI.note("")

    init(title: String, detail: String) {
        super.init(frame: .zero)
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        let detailLabel = NSTextField(wrappingLabelWithString: detail)
        detailLabel.preferredMaxLayoutWidth = 340
        statusLabel.preferredMaxLayoutWidth = 340
        let text = NSStackView(views: [titleLabel, detailLabel, statusLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)

        checkmark.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "완료")
        checkmark.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
        checkmark.contentTintColor = .systemGreen
        button.bezelStyle = .rounded
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)

        orientation = .horizontal
        alignment = .top
        spacing = 12
        setViews([text, NSView(), checkmark, button], in: .leading)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// - Parameter button: 단추 제목. nil이면 단추를 숨긴다.
    func show(done: Bool, status: String, button title: String?) {
        checkmark.isHidden = !done
        statusLabel.stringValue = status
        button.isHidden = title == nil
        button.isEnabled = true
        if let title { button.title = title }
    }
}
