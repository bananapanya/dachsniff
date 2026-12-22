import AppKit
import DachsniffCore

/// "일반" 탭: 터미널 앱, 로그인 시 실행, 기본 파일 뷰어, 자동 업데이트, 초기 설정 창 열기.
final class GeneralSettingsViewController: NSViewController {
    private let terminal: TerminalSettingsControlling
    private let launchAtLogin: LaunchAtLoginControlling
    private let defaultViewer: DefaultViewerControlling
    private let updates: UpdateControlling?
    private let showSetupAssistant: (() -> Void)?

    private let terminalPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let loginCheckbox = NSButton(checkboxWithTitle: "로그인할 때 Dachsniff 열기", target: nil, action: nil)
    private let loginNote = SettingsUI.note("")
    private let loginSettingsButton = NSButton(title: "로그인 항목 열기", target: nil, action: nil)
    private let viewerStatus = NSTextField(wrappingLabelWithString: "")
    private let registerButton = NSButton(title: "Dachsniff를 기본 파일 뷰어로 등록", target: nil, action: nil)
    private let restoreButton = NSButton(title: "이전 설정 복원", target: nil, action: nil)
    private let updateCheckbox = NSButton(checkboxWithTitle: "업데이트 자동 확인", target: nil, action: nil)
    private let updateNote = SettingsUI.note("")
    private let updateButton = NSButton(title: "지금 확인", target: nil, action: nil)
    private let setupButton = NSButton(title: "초기 설정…", target: nil, action: nil)
    private let otherAppTag = -1
    private var activeObserver: NSObjectProtocol?

    init(terminal: TerminalSettingsControlling, launchAtLogin: LaunchAtLoginControlling, defaultViewer: DefaultViewerControlling,
         updates: UpdateControlling? = nil, showSetupAssistant: (() -> Void)? = nil) {
        self.terminal = terminal
        self.launchAtLogin = launchAtLogin
        self.defaultViewer = defaultViewer
        self.updates = updates
        self.showSetupAssistant = showSetupAssistant
        super.init(nibName: nil, bundle: nil)
        title = "일반"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 뷰 구성

    override func loadView() {
        terminalPopUp.target = self
        terminalPopUp.action = #selector(terminalChanged(_:))
        loginCheckbox.target = self
        loginCheckbox.action = #selector(loginToggled(_:))
        loginSettingsButton.target = self
        loginSettingsButton.action = #selector(openLoginItems(_:))
        registerButton.target = self
        registerButton.action = #selector(registerViewer(_:))
        restoreButton.target = self
        restoreButton.action = #selector(restoreViewer(_:))
        updateCheckbox.target = self
        updateCheckbox.action = #selector(updatesToggled(_:))
        updateButton.target = self
        updateButton.action = #selector(checkForUpdates(_:))
        updateCheckbox.toolTip = "6시간마다 새 버전을 확인하고, 찾으면 내려받아 앱을 종료할 때 설치합니다."
        setupButton.target = self
        setupButton.action = #selector(openSetupAssistant(_:))
        setupButton.isHidden = showSetupAssistant == nil
        [loginSettingsButton, registerButton, restoreButton, updateButton, setupButton].forEach { $0.bezelStyle = .rounded }
        terminalPopUp.setAccessibilityLabel("터미널 앱")
        terminalPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true

        let terminalRow = SettingsUI.row(SettingsUI.heading("터미널 앱"), trailing: terminalPopUp)
        let startup = SettingsUI.section([terminalRow, loginCheckbox, loginNote, loginSettingsButton], spacing: 6)
        startup.setCustomSpacing(12, after: terminalRow)

        let viewerNote = SettingsUI.note("데스크탑 아이콘은 Finder가 관리합니다. 일부 앱에서는 계속 Finder가 열립니다.")
        for label in [viewerStatus, viewerNote, loginNote, updateNote] {
            label.preferredMaxLayoutWidth = SettingsUI.sectionWidth
        }
        let viewerTitle = SettingsUI.row(SettingsUI.heading("기본 파일 뷰어"), trailing: setupButton)
        let viewerButtons = NSStackView(views: [registerButton, restoreButton])
        let viewer = SettingsUI.section([viewerTitle, viewerStatus, viewerButtons, viewerNote], spacing: 9)

        let stack = NSStackView(views: [startup, viewer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        if updates != nil {
            let title = SettingsUI.row(SettingsUI.heading("업데이트"), trailing: updateButton)
            stack.addArrangedSubview(SettingsUI.section([title, updateCheckbox, updateNote], spacing: 7))
        }
        view = SettingsUI.container(stack, width: 520)
        preferredContentSize = view.fittingSize
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        updates?.onChange = { [weak self] in self?.refreshUpdates() }
        // 시스템 설정에서 로그인 항목을 허용하고 돌아왔을 때 바로 반영한다.
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshLogin()
            self?.refreshViewer()
        }
        refresh()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        updates?.onChange = nil
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        activeObserver = nil
    }

    // MARK: - 표시

    func refresh() {
        reloadTerminals()
        refreshLogin()
        refreshViewer()
        refreshUpdates()
    }

    private func reloadTerminals() {
        terminalPopUp.removeAllItems()
        for choice in terminal.availableTerminals {
            terminalPopUp.addItem(withTitle: choice.name)
            terminalPopUp.lastItem?.representedObject = choice.bundleID
        }
        terminalPopUp.menu?.addItem(.separator())
        terminalPopUp.addItem(withTitle: "다른 앱 선택…")
        terminalPopUp.lastItem?.tag = otherAppTag
        if let index = terminalPopUp.itemArray.firstIndex(where: { $0.representedObject as? String == terminal.terminalBundleID }) {
            terminalPopUp.selectItem(at: index)
        }
    }

    private func refreshLogin() {
        let status = launchAtLogin.status
        loginCheckbox.state = (status == .enabled || status == .requiresApproval) ? .on : .off
        loginCheckbox.isEnabled = status != .unavailable || launchAtLogin.environmentProblem == nil
        loginSettingsButton.isHidden = status != .requiresApproval
        var lines: [String] = []
        if status == .requiresApproval { lines.append("시스템 설정 > 일반 > 로그인 항목에서 Dachsniff를 허용하세요.") }
        if let problem = launchAtLogin.environmentProblem { lines.append(problem) }
        loginNote.stringValue = lines.joined(separator: "\n")
        loginNote.isHidden = lines.isEmpty
    }

    private func refreshViewer() {
        let status = defaultViewer.status
        let handler = status.folderHandlerBundleID.map(SettingsUI.appName(forBundleID:)) ?? "알 수 없음"
        let viewer = status.fileViewerBundleID.map(SettingsUI.appName(forBundleID:)) ?? "Finder"
        if status.isRegistered && !status.isFolderHandler {
            viewerStatus.stringValue = "‘Finder에서 보기’는 Dachsniff에서 열립니다. 폴더는 기존 앱(\(handler))에서 열립니다."
        } else if status.isRegistered {
            viewerStatus.stringValue = "‘Finder에서 보기’와 폴더 열기에 Dachsniff를 사용합니다."
        } else {
            let note = status.isPartial ? "일부 설정만 적용되었습니다.\n" : ""
            viewerStatus.stringValue = note + "‘Finder에서 보기’ · \(viewer)    폴더 열기 · \(handler)"
        }
        registerButton.isEnabled = !status.isRegistered
        restoreButton.isEnabled = status.isFileViewer || status.isFolderHandler
    }

    private func refreshUpdates() {
        guard let updates else { return }
        updateCheckbox.state = updates.isAutomatic ? .on : .off
        updateCheckbox.isEnabled = updates.problem == nil
        updateNote.stringValue = [updates.statusText, updates.problem].compactMap { $0 }.joined(separator: "\n")
        updateButton.title = updates.buttonTitle
    }

    // MARK: - 동작

    @objc private func terminalChanged(_ sender: NSPopUpButton) {
        guard let item = sender.selectedItem else { return }
        if item.tag == otherAppTag {
            chooseOtherTerminal()
        } else if let bundleID = item.representedObject as? String {
            terminal.terminalBundleID = bundleID
        }
        reloadTerminals()
    }

    private func chooseOtherTerminal() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.message = "터미널 앱을 선택하세요."
        guard panel.runModal() == .OK, let url = panel.url, let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
        terminal.terminalBundleID = bundleID
    }

    @objc private func loginToggled(_ sender: NSButton) {
        do {
            if sender.state == .on { try launchAtLogin.enable() } else { try launchAtLogin.disable() }
        } catch {
            SettingsUI.showError(error, in: view.window)
        }
        refreshLogin()
    }

    @objc private func openLoginItems(_ sender: Any?) {
        launchAtLogin.openSystemSettings()
    }

    @objc private func updatesToggled(_ sender: NSButton) {
        updates?.isAutomatic = sender.state == .on
        refreshUpdates()
    }

    @objc private func checkForUpdates(_ sender: Any?) {
        updates?.checkNow()
    }

    @objc private func openSetupAssistant(_ sender: Any?) {
        showSetupAssistant?()
    }

    @objc private func registerViewer(_ sender: Any?) {
        changeViewer { try await $0.register() }
    }

    @objc private func restoreViewer(_ sender: Any?) {
        changeViewer { try await $0.restore() }
    }

    private func changeViewer(_ change: @escaping (DefaultViewerControlling) async throws -> Void) {
        registerButton.isEnabled = false
        restoreButton.isEnabled = false
        Task { @MainActor in
            do {
                try await change(defaultViewer)
            } catch {
                SettingsUI.showError(error, in: view.window)
            }
            refreshViewer()
        }
    }
}
