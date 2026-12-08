import AppKit
import DachsniffCore

/// "일반" 탭: 터미널 앱, 로그인 시 실행, 기본 파일 뷰어, 자동 업데이트, "Finder 대신 쓰기" 안내 창 열기.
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
    private let restoreButton = NSButton(title: "Finder로 되돌리기", target: nil, action: nil)
    private let updateCheckbox = NSButton(checkboxWithTitle: "새 버전을 자동으로 받아 설치", target: nil, action: nil)
    private let updateNote = SettingsUI.note("")
    private let updateButton = NSButton(title: "지금 확인", target: nil, action: nil)
    private let setupButton = NSButton(title: "Finder 대신 쓰기 안내…", target: nil, action: nil)
    private let otherAppTag = -1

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
        setupButton.target = self
        setupButton.action = #selector(openSetupAssistant(_:))
        setupButton.isHidden = showSetupAssistant == nil
        [loginSettingsButton, registerButton, restoreButton, updateButton, setupButton].forEach { $0.bezelStyle = .rounded }
        viewerStatus.preferredMaxLayoutWidth = 340
        loginNote.preferredMaxLayoutWidth = 340
        updateNote.preferredMaxLayoutWidth = 340

        let loginColumn = column([loginCheckbox, loginNote, loginSettingsButton])
        let viewerButtons = NSStackView(views: [registerButton, restoreButton])
        viewerButtons.orientation = .vertical
        viewerButtons.alignment = .leading
        let viewerNote = SettingsUI.note("일부 앱의 \"Finder에서 보기\"는 Dachsniff로 넘어오지 않습니다. 데스크탑 아이콘은 계속 Finder가 담당합니다.")
        viewerNote.preferredMaxLayoutWidth = 340
        let viewerColumn = column([viewerStatus, viewerButtons, viewerNote])

        let grid = NSGridView(views: [
            [label("터미널 앱:"), terminalPopUp],
            [label("로그인 시 실행:"), loginColumn],
            [label("기본 파일 뷰어:"), viewerColumn],
            [label("업데이트:"), column([updateCheckbox, updateNote, updateButton])],
            [NSGridCell.emptyContentView, setupButton],
        ])
        grid.rowSpacing = 20
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 340
        for index in 0..<grid.numberOfRows { grid.row(at: index).rowAlignment = .firstBaseline }
        grid.row(at: 3).isHidden = updates == nil

        view = SettingsUI.container(grid, width: 520)
        preferredContentSize = view.fittingSize
    }

    private func label(_ text: String) -> NSTextField {
        NSTextField(labelWithString: text)
    }

    private func column(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        return stack
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        updates?.onChange = { [weak self] in self?.refreshUpdates() }
        refresh()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        updates?.onChange = nil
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
        if status == .requiresApproval { lines.append("시스템 설정 > 일반 > 로그인 항목에서 허용해야 합니다.") }
        if let problem = launchAtLogin.environmentProblem { lines.append(problem) }
        loginNote.stringValue = lines.joined(separator: "\n")
        loginNote.isHidden = lines.isEmpty
    }

    private func refreshViewer() {
        let status = defaultViewer.status
        let handler = status.folderHandlerBundleID.map(SettingsUI.appName(forBundleID:)) ?? "알 수 없음"
        let viewer = status.fileViewerBundleID.map(SettingsUI.appName(forBundleID:)) ?? "Finder"
        if status.isRegistered && !status.isFolderHandler {
            viewerStatus.stringValue = "Dachsniff가 기본 파일 뷰어입니다(\"Finder에서 보기\"). 폴더의 기본 앱은 macOS가 바꾸지 못하게 막아 두어 \(handler)이(가) 엽니다."
        } else if status.isRegistered {
            viewerStatus.stringValue = "Dachsniff가 기본 파일 뷰어입니다."
        } else if status.isPartial {
            viewerStatus.stringValue = "일부만 등록되어 있습니다. 폴더 열기: \(handler), \"Finder에서 보기\": \(viewer)"
        } else {
            viewerStatus.stringValue = "지금은 \(handler)이(가) 폴더를 엽니다. \"Finder에서 보기\": \(viewer)"
        }
        registerButton.isEnabled = !status.isRegistered
        restoreButton.isEnabled = status.isFileViewer || status.isFolderHandler
    }

    private func refreshUpdates() {
        guard let updates else { return }
        updateCheckbox.state = updates.isAutomatic ? .on : .off
        updateCheckbox.isEnabled = updates.problem == nil
        updateNote.stringValue = [updates.statusText, updates.problem].compactMap { $0 }.joined(separator: "\n")
        updateButton.isEnabled = updates.problem == nil && updates.canCheck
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
        panel.message = "터미널로 쓸 앱을 고르세요."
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
