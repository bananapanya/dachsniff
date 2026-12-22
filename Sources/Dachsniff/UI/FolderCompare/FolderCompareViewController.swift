import AppKit
import DachsniffCore
import Quartz

/// 폴더 비교 창의 내용: 위에 비교할 두 폴더와 골라 보기, 가운데 서로 다른 항목의 표, 아래에 상태와 복사 단추.
/// 복사는 `+Copy.swift`, 메뉴와 키 입력은 `+Commands.swift`에 있다.
final class FolderCompareViewController: NSViewController {
    /// 비교할 폴더를 바꿨을 때.
    var onFoldersChange: (() -> Void)?
    /// 항목을 탐색 창에서 보여 준다. 두 번째 인자는 그 항목이 든, 비교한 폴더.
    var onReveal: ((_ item: URL, _ folder: URL) -> Void)?

    let session = FolderCompareSession()
    let fileOperations: FileOperationCoordinator
    let results = FolderCompareResultsView()
    let previewService = PreviewService()
    private(set) var folders: BothSides<URL?>
    private(set) var filter = FolderCompareFilter.all
    private var sort = FolderCompareSort()

    /// 복사하고 있는 줄(`FolderCompareRow.id`)과 놓을 쪽.
    var copying: [Int: FolderCompareSide] = [:]
    /// 방금 끝난 복사를 알리는 말.
    var message: String?
    /// 비교를 시작한 뒤 폴더 안이 바뀌어 결과가 맞지 않는지.
    var isOutdated = false
    /// 비교할 폴더의 실제 경로를 알기 전에 온 변경 알림.
    private var earlyChanges: Set<String> = []
    /// 이 창에서 한 복사의 폴더 변경 알림은 건너뛴다(결과에 이미 반영했다).
    var skipsNextChange = false
    /// 고른 줄이 저절로 모두 사라진 때(`systemUptime`).
    private(set) var selectionVanishedAt: TimeInterval = 0
    /// 대치하기 전에 묻는 곳. 시험에서 바꿔 끼운다.
    lazy var confirm: (_ title: String, _ details: String, @escaping (Bool) -> Void) -> Void = { [weak self] in
        self?.askInSheet(title: $0, details: $1, reply: $2)
    }

    private let folderViews = BothSides(left: FolderCompareRootView(side: .left), right: FolderCompareRootView(side: .right))
    let filterControl = NSSegmentedControl(labels: FolderCompareFilter.allCases.map { _ in "" }, trackingMode: .selectOne, target: nil, action: nil)
    let compareButton = NSButton(title: "다시 비교", target: nil, action: nil)
    let copyButtons = BothSides(left: NSButton(title: "", target: nil, action: nil), right: NSButton(title: "", target: nil, action: nil))
    let statusLabel = NSTextField(labelWithString: "")
    let emptyLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private var changeObservation: Observation?

    init(folders: BothSides<URL?>, fileOperations: FileOperationCoordinator) {
        self.folders = folders
        self.fileOperations = fileOperations
        super.init(nibName: nil, bundle: nil)
        session.onChange = { [weak self] in self?.sessionDidChange(rowsChanged: $0) }
        changeObservation = fileOperations.observeChangedFolders { [weak self] in self?.foldersDidChange($0) }
        previewService.urlsProvider = { [weak self] in self?.previewURLs ?? [] }
        previewService.keyHandler = { [weak self] in self?.handlePreviewKey($0) ?? false }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    // MARK: - 비교

    /// 두 폴더가 다 있으면 비교를 시작한다.
    func compare() {
        guard let left = folders.left, let right = folders.right else { return updateControls() }
        copying = [:]
        message = nil
        isOutdated = false
        earlyChanges = []
        session.start(left: left, right: right)
    }

    func setFolder(_ url: URL, on side: FolderCompareSide) {
        folders[side] = url
        folderViews[side].show(url)
        onFoldersChange?()
        compare()
    }

    private func chooseFolder(on side: FolderCompareSide) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "비교할 \(FolderCompareText.name(of: side)) 폴더를 선택하세요."
        panel.prompt = "선택"
        panel.directoryURL = folders[side] ?? folders[side.other]?.deletingLastPathComponent()
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            if response == .OK, let url = panel.url { self?.setFolder(url, on: side) }
        }
        guard let window = view.window else { return finish(panel.runModal()) }
        panel.beginSheetModal(for: window, completionHandler: finish)
    }

    /// 다른 작업(다른 창, 실행 취소)이 비교한 폴더 안을 바꾸면 다시 비교하라고 알린다.
    /// 비교하는 동안의 변경도 이미 읽은 폴더의 것일 수 있어 똑같이 알린다.
    private func foldersDidChange(_ keys: Set<String>) {
        if skipsNextChange {
            skipsNextChange = false
        } else if session.folderKeys != nil {
            noteChanges(in: keys)
        } else if session.isRunning {
            earlyChanges.formUnion(keys)
        }
    }

    private func noteChanges(in keys: Set<String>) {
        guard let roots = session.folderKeys, !isOutdated,
              keys.contains(where: { Self.isInside($0, roots.left) || Self.isInside($0, roots.right) }) else { return }
        isOutdated = true
        updateControls()
    }

    static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? folder : folder + "/")
    }

    // MARK: - 그리기

    private func sessionDidChange(rowsChanged: Bool) {
        if session.folderKeys != nil, !earlyChanges.isEmpty {
            noteChanges(in: earlyChanges)
            earlyChanges = []
        }
        if rowsChanged { showRows() }
        updateControls()
    }

    /// 골라 보기와 정렬에 맞춰 줄을 다시 보인다.
    func showRows() {
        let comparison = session.comparison
        for (segment, filter) in FolderCompareFilter.allCases.enumerated() {
            filterControl.setLabel(FolderCompareText.filter(filter, count: comparison?.count(filter) ?? 0), forSegment: segment)
        }
        results.show(comparison?.rows(filter, sortedBy: sort) ?? [], of: comparison, copying: copying)
        previewService.refresh()
    }

    func updateControls() {
        let running = session.isRunning
        running ? spinner.startAnimation(nil) : spinner.stopAnimation(nil)
        spinner.isHidden = !running
        compareButton.title = running ? "중단" : "다시 비교"
        compareButton.keyEquivalent = running ? "\u{1b}" : ""
        compareButton.isEnabled = running || canCompare
        filterControl.isEnabled = session.comparison != nil
        statusLabel.stringValue = statusText
        statusLabel.toolTip = session.comparison.flatMap(FolderCompareText.unreadList).map { "읽지 못한 폴더\n\($0)" }
        emptyLabel.stringValue = results.rows.isEmpty ? emptyText : ""
        for side in FolderCompareSide.allCases {
            let count = candidates(to: side).count
            copyButtons[side].title = FolderCompareText.copyButton(to: side, count: count)
            copyButtons[side].isEnabled = count > 0
        }
    }

    var canCompare: Bool { folders.left != nil && folders.right != nil }

    private var statusText: String {
        if case .comparing(let progress) = session.state { return FolderCompareText.progress(progress) }
        guard let comparison = session.comparison else { return "" }
        if isOutdated { return "폴더 내용이 바뀌었습니다. 다시 비교하세요." }
        if let checking = session.checking { return FolderCompareText.progress(checking) }
        return message ?? FolderCompareText.summary(comparison)
    }

    private var emptyText: String {
        switch session.state {
        case .waiting: return "비교할 폴더를 양쪽에 선택하세요."
        case .comparing: return ""
        case .stopped: return "비교를 중단했습니다."
        case .failed(let failure): return FolderCompareText.failure(failure)
        case .compared: return session.comparison?.rows.isEmpty == true ? "다른 항목이 없습니다." : "해당하는 항목이 없습니다."
        }
    }

    // MARK: - 구성

    override func loadView() {
        view = PanelBackground(frame: NSRect(x: 0, y: 0, width: 1000, height: 600))
        for side in FolderCompareSide.allCases {
            folderViews[side].show(folders[side])
            folderViews[side].onChoose = { [weak self] in self?.chooseFolder(on: side) }
            folderViews[side].onDrop = { [weak self] in self?.setFolder($0, on: side) }
            setUpCopyButton(side)
        }
        setUpControls()
        setUpResults()

        let foldersRow = NSStackView(views: [folderViews.left, folderViews.right])
        foldersRow.distribution = .fillEqually
        foldersRow.spacing = 10
        let filterRow = NSStackView(views: [filterControl, Self.spacer(), compareButton])
        let bottomRow = NSStackView(views: [spinner, statusLabel, Self.spacer(), copyButtons.left, copyButtons.right])
        bottomRow.spacing = 8
        let stack = NSStackView(views: [foldersRow, filterRow, results, bottomRow])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
            emptyLabel.centerXAnchor.constraint(equalTo: results.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: results.centerYAnchor),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualTo: results.widthAnchor, constant: -40),
        ])
        for row in [foldersRow, filterRow, results, bottomRow] {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        showRows()
        updateControls()
    }

    private func setUpControls() {
        filterControl.target = self
        filterControl.action = #selector(filterChanged(_:))
        filterControl.selectedSegment = filter.rawValue
        compareButton.bezelStyle = .rounded
        compareButton.target = self
        compareButton.action = #selector(compareOrStop(_:))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.alignment = .center
        emptyLabel.lineBreakMode = .byWordWrapping
        emptyLabel.maximumNumberOfLines = 0
    }

    private func setUpResults() {
        Theme.roundContent(results)
        results.onSelectionChange = { [weak self] in
            self?.updateControls()
            self?.previewService.refresh()
        }
        results.onSelectionVanish = { [weak self] in self?.selectionVanishedAt = ProcessInfo.processInfo.systemUptime }
        results.onSort = { [weak self] in
            self?.sort = $0
            self?.showRows()
            self?.results.scrollToTop()
        }
        results.onOpen = { [weak self] row, side in self?.reveal(row, on: side) }
        results.onKey = { [weak self] in self?.handleTableKey($0) ?? false }
        results.menuItems = { [weak self] in self?.contextMenuItems(for: $0) ?? [] }
    }

    private func setUpCopyButton(_ side: FolderCompareSide) {
        let button = copyButtons[side]
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName: side == .left ? "arrow.left" : "arrow.right", accessibilityDescription: nil)
        button.imagePosition = side == .left ? .imageLeading : .imageTrailing
        button.target = self
        button.action = side == .left ? #selector(copyToLeft(_:)) : #selector(copyToRight(_:))
        let source = FolderCompareText.name(of: side.other), target = FolderCompareText.name(of: side)
        button.toolTip = "선택한 항목을 복사합니다. 선택하지 않으면 \(target)에 없는 항목과 \(source)이 최신인 항목을 복사합니다."
    }

    private static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        return view
    }

    // MARK: - 단추

    @objc private func filterChanged(_ sender: NSSegmentedControl) {
        filter = FolderCompareFilter(rawValue: sender.selectedSegment) ?? .all
        showRows()
        updateControls()
        results.scrollToTop()
    }

    @objc func compareOrStop(_ sender: Any?) {
        session.isRunning ? session.stop() : compare()
    }

    // MARK: - Quick Look

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { previewService.attach(to: panel) }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { previewService.detach(from: panel) }
}
