import AppKit
import FinderPlusCore

/// 탐색 화면 하나(경로 바 + 목록 + 상태 표시)의 조율.
/// 2단계의 분할에서는 이 컨트롤러가 분할 한 칸이 된다.
final class BrowserViewController: NSViewController {
    /// 현재 위치가 바뀔 때마다 호출된다.
    var onNavigate: ((URL) -> Void)?

    private let pathBar = PathBarController()
    private let fileList = FileListViewController()
    private let statusLabel = NSTextField(labelWithString: "")

    private let loader = DirectoryLoader()
    private let resolver = PathResolver()
    private let launcher = ExternalLauncher()
    private let settings = BrowserSettings()

    private var history: NavigationHistory
    private var loadGeneration = 0

    private lazy var backButton: NSButton = makeButton(symbol: "chevron.left", tooltip: "뒤로", action: #selector(goBack(_:)))
    private lazy var forwardButton: NSButton = makeButton(symbol: "chevron.right", tooltip: "앞으로", action: #selector(goForward(_:)))
    private lazy var upButton: NSButton = makeButton(symbol: "arrow.up", tooltip: "상위 폴더", action: #selector(goUp(_:)))
    private lazy var terminalButton: NSButton = makeButton(symbol: "terminal", tooltip: "여기서 터미널 열기", action: #selector(openTerminalHere(_:)))

    init(startURL: URL) {
        history = NavigationHistory(start: startURL.standardizedFileURL)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    // MARK: - 뷰 구성

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 640))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(pathBar)
        addChild(fileList)
        layoutContents()
        bindChildren()
        showCurrentDirectory()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        fileList.focus()
    }

    private func layoutContents() {
        let toolbar = NSStackView(views: [backButton, forwardButton, upButton, pathBar.view, terminalButton])
        toolbar.orientation = .horizontal
        toolbar.spacing = 6
        toolbar.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        toolbar.setHuggingPriority(.defaultHigh, for: .vertical)
        pathBar.view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let listView = fileList.view
        let contents: [NSView] = [toolbar, listView, statusLabel]
        for content in contents {
            content.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(content)
        }
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: view.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            listView.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            listView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            listView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            statusLabel.topAnchor.constraint(equalTo: listView.bottomAnchor, constant: 4),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            statusLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
        ])
    }

    private func bindChildren() {
        pathBar.onSelect = { [weak self] url in
            self?.navigate(to: url)
        }
        pathBar.onSubmit = { [weak self] text in
            self?.submitPath(text) ?? false
        }
        pathBar.onFinishEditing = { [weak self] in
            self?.fileList.focus()
        }
        fileList.onOpen = { [weak self] items in
            self?.open(items)
        }
        fileList.onBack = { [weak self] in
            self?.goBack(nil)
        }
        fileList.onSelectionChange = { [weak self] in
            self?.updateStatus()
        }
        fileList.contextMenu = makeContextMenu()
    }

    private func makeButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.toolTip = tooltip
        return button
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(makeContextItem("열기", #selector(openSelection(_:))))
        menu.addItem(makeContextItem("터미널에서 열기", #selector(openTerminalForSelection(_:))))
        menu.addItem(.separator())
        menu.addItem(makeContextItem("Finder에서 보기", #selector(revealInFinder(_:))))
        menu.addItem(makeContextItem("경로 복사", #selector(copyPath(_:))))
        return menu
    }

    private func makeContextItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - 탐색

    private func navigate(to url: URL) {
        history.visit(url.standardizedFileURL)
        showCurrentDirectory()
    }

    /// 현재 위치를 화면에 반영한다. `child`가 있으면 목록에서 그 항목을 선택한다.
    private func showCurrentDirectory(selecting child: URL? = nil) {
        let url = history.current
        pathBar.show(url)
        backButton.isEnabled = history.canGoBack
        forwardButton.isEnabled = history.canGoForward
        upButton.isEnabled = hasParent(url)
        onNavigate?(url)
        reload(selecting: child)
    }

    /// 목록을 백그라운드에서 읽는다. 읽는 동안 위치가 바뀌면 결과를 버린다.
    private func reload(selecting child: URL? = nil) {
        let url = history.current
        let includeHidden = settings.showHiddenFiles
        let loader = self.loader

        loadGeneration += 1
        let generation = loadGeneration

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try loader.load(url, includeHidden: includeHidden) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadGeneration == generation else { return }
                self.apply(result, selecting: child)
            }
        }
    }

    private func apply(_ result: Result<[FileItem], Error>, selecting child: URL?) {
        switch result {
        case .success(let items):
            fileList.show(items)
            if let child {
                fileList.select(child)
            }
            updateStatus()
        case .failure(let error):
            fileList.show([])
            statusLabel.stringValue = error.localizedDescription
        }
    }

    private func submitPath(_ text: String) -> Bool {
        do {
            navigate(to: try resolver.resolveDirectory(text))
            return true
        } catch {
            statusLabel.stringValue = error.localizedDescription
            return false
        }
    }

    /// 폴더 하나면 들어가고, 그 외에는 파일을 기본 앱으로 연다.
    private func open(_ items: [FileItem]) {
        if items.count == 1, let folder = items.first, folder.isBrowsable {
            navigate(to: folder.url)
            return
        }
        for item in items where !item.isBrowsable {
            launcher.open(item.url)
        }
    }

    private func openTerminal(at directory: URL) {
        let bundleID = settings.terminalBundleID
        if !launcher.openTerminal(at: directory, bundleID: bundleID) {
            statusLabel.stringValue = "터미널 앱을 찾을 수 없습니다: \(bundleID)"
        }
    }

    private func updateStatus() {
        let total = fileList.itemCount
        let selected = fileList.selectedItems.count
        statusLabel.stringValue = selected > 0 ? "\(total)개 중 \(selected)개 선택" : "\(total)개 항목"
    }

    private func hasParent(_ url: URL) -> Bool {
        url.pathComponents.count > 1
    }

    /// 액션 대상 URL. 선택이 없으면 현재 폴더.
    private var actionURLs: [URL] {
        let urls = fileList.actionItems.map(\.url)
        return urls.isEmpty ? [history.current] : urls
    }

    // MARK: - 메뉴/버튼 액션

    @objc func goBack(_ sender: Any?) {
        let from = history.current
        guard history.goBack() != nil else { return }
        showCurrentDirectory(selecting: from)
    }

    @objc func goForward(_ sender: Any?) {
        guard history.goForward() != nil else { return }
        showCurrentDirectory()
    }

    @objc func goUp(_ sender: Any?) {
        let from = history.current
        guard hasParent(from) else { return }
        history.visit(from.deletingLastPathComponent().standardizedFileURL)
        showCurrentDirectory(selecting: from)
    }

    @objc func goHome(_ sender: Any?) {
        navigate(to: FileManager.default.homeDirectoryForCurrentUser)
    }

    @objc func editPath(_ sender: Any?) {
        pathBar.beginEditing()
    }

    @objc func reloadDirectory(_ sender: Any?) {
        reload()
    }

    @objc func toggleHiddenFiles(_ sender: Any?) {
        settings.showHiddenFiles = !settings.showHiddenFiles
        reload()
    }

    @objc func openSelection(_ sender: Any?) {
        open(fileList.actionItems)
    }

    @objc func togglePreview(_ sender: Any?) {
        fileList.togglePreview()
    }

    @objc func openTerminalHere(_ sender: Any?) {
        openTerminal(at: history.current)
    }

    /// 폴더 하나를 대상으로 했으면 그 폴더에서, 아니면 현재 폴더에서 연다.
    @objc func openTerminalForSelection(_ sender: Any?) {
        let items = fileList.actionItems
        let isSingleFolder = items.count == 1 && items[0].isBrowsable
        openTerminal(at: isSingleFolder ? items[0].url : history.current)
    }

    @objc func revealInFinder(_ sender: Any?) {
        launcher.revealInFinder(actionURLs)
    }

    @objc func copyPath(_ sender: Any?) {
        let paths = actionURLs.map(\.path).joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(paths, forType: .string)
    }
}

// MARK: - NSMenuItemValidation

extension BrowserViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let action = menuItem.action else { return true }

        if action == #selector(goBack(_:)) { return history.canGoBack }
        if action == #selector(goForward(_:)) { return history.canGoForward }
        if action == #selector(goUp(_:)) { return hasParent(history.current) }
        if action == #selector(openSelection(_:)) || action == #selector(togglePreview(_:)) {
            return !fileList.actionItems.isEmpty
        }
        if action == #selector(toggleHiddenFiles(_:)) {
            menuItem.state = settings.showHiddenFiles ? .on : .off
        }
        return true
    }
}
