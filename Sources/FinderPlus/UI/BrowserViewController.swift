import AppKit
import FinderPlusCore

/// 탐색 화면 하나(경로 바 + 목록 + 상태 표시)의 조율. 창의 탭 하나가 이 컨트롤러 하나다.
///
/// 탭·분할·즐겨찾기는 모른다. 그런 요청은 `onXxx` 콜백으로 창에 넘긴다.
/// 메뉴·버튼 액션은 `+Actions.swift`, 파일 작업 명령은 `+FileCommands.swift`,
/// 파일 작업 연결(작업 뒤 다시 읽기·선택, 끌어 놓기)은 `+FileOperations.swift`,
/// 칸 안 검색(⌘F)은 `+Search.swift`와 `PaneSearchController`에 있다.
final class BrowserViewController: NSViewController {
    /// 현재 위치가 바뀔 때마다 호출된다(처음 표시할 때 포함).
    var onNavigate: ((URL) -> Void)?
    /// ⌘-더블클릭이나 메뉴로 폴더를 새 탭에서 열 때.
    var onOpenInNewTab: ((URL) -> Void)?
    /// 메뉴로 폴더를 오른쪽 새 분할에서 열 때.
    var onOpenInSplit: ((URL) -> Void)?
    /// "즐겨찾기에 추가". `canAddToFavorites`가 false를 돌려주는 폴더에는 메뉴가 꺼진다.
    var onAddToFavorites: ((URL) -> Void)?
    var canAddToFavorites: ((URL) -> Bool)?

    let pathBar = PathBarController()
    let fileList = FileListViewController()
    let statusLabel = NSTextField(labelWithString: "")
    /// 이 탭의 칸 안 검색(막대, 결과).
    let search = PaneSearchController()

    private let loader = DirectoryLoader()
    private let resolver = PathResolver()
    let launcher = ExternalLauncher()
    let settings = BrowserSettings()

    var history: NavigationHistory
    private var loadGeneration = 0
    private var settingsToken: NSObjectProtocol?

    /// 앱 전체의 파일 작업 창구. 창이 탐색 화면을 만들 때 넣는다. 없으면 파일 작업 메뉴가 꺼진다.
    var fileOperations: FileOperationCoordinator? {
        didSet { observeFileOperations() }
    }
    var fileObservations: [Any] = []
    /// 앱 전체의 퀵서치 색인. 칸 안 검색이 이름 결과를 바로 보여 주는 데 쓴다. 없으면 Spotlight만 쓴다.
    var searchIndex: SearchIndexService? {
        get { search.searchIndex }
        set { search.searchIndex = newValue }
    }
    /// 다음에 목록을 읽은 뒤 선택할 항목(작업 결과, 상위로 올라간 뒤의 원래 폴더 등).
    /// 목록에 나타날 때까지 유지하고, 다른 폴더로 가면 버린다.
    var pendingSelection: (urls: [URL], rename: Bool)?
    /// 마지막으로 목록에 반영한 폴더. 같은 폴더를 다시 읽으면 선택과 스크롤 위치를 지킨다.
    private var shownURL: URL?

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

    deinit {
        if let settingsToken {
            NotificationCenter.default.removeObserver(settingsToken)
        }
    }

    // MARK: - 외부 인터페이스

    /// 지금 보여 주는 폴더.
    var currentURL: URL { history.current }

    /// 다른 폴더로 이동한다(사이드바 클릭 등). 이력에 남는다.
    func navigate(to url: URL) {
        history.visit(url.standardizedFileURL)
        showCurrentDirectory()
    }

    /// 글자를 편집하는 중인지(경로 입력, 이름 변경). 그동안 ⌘Z·⌘X 등은 글자 편집이 받는다.
    var isEditingText: Bool {
        view.window?.firstResponder is NSText
    }

    /// 글자를 편집하는 동안에는 실행 취소·복귀를 창(글자 편집의 실행 취소)에 넘긴다.
    /// 오려두기·복사하기·붙여넣기는 입력란이 응답자 체인에서 먼저 받는다.
    override func responds(to aSelector: Selector!) -> Bool {
        if Self.textEditingActions.contains(aSelector), isEditingText {
            return false
        }
        return super.responds(to: aSelector)
    }

    private static let textEditingActions: Set<Selector> = [#selector(BrowserViewController.undo(_:)), #selector(BrowserViewController.redo(_:))]

    /// 목록에 키보드 포커스를 준다.
    func focus() {
        fileList.focus()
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
        configureSearch()
        observeSettings()
        showCurrentDirectory()
    }

    private func layoutContents() {
        let toolbar = NSStackView(views: [backButton, forwardButton, upButton, pathBar.view, terminalButton])
        toolbar.orientation = .horizontal
        toolbar.spacing = 6
        toolbar.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        toolbar.setHuggingPriority(.defaultHigh, for: .vertical)
        // 좁은 칸에서는 경로 바가 먼저 줄어든다.
        toolbar.setClippingResistancePriority(.defaultLow, for: .horizontal)
        pathBar.view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        pathBar.view.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // 경로 줄 아래에 검색 막대(⌘F)가 내려온다. 숨긴 막대는 쌓인 뷰가 자리를 접는다.
        let header = NSStackView(views: [toolbar, search.bar])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 0
        header.setHuggingPriority(.defaultHigh, for: .vertical)
        for row in header.arrangedSubviews {
            row.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        }

        let listView = fileList.view
        let contents: [NSView] = [header, listView, statusLabel]
        for content in contents {
            content.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(content)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            listView.topAnchor.constraint(equalTo: header.bottomAnchor),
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
        fileList.onOpenInNewTab = { [weak self] items in
            self?.openInNewTabs(items)
        }
        fileList.onBack = { [weak self] in
            self?.goBack(nil)
        }
        fileList.onSelectionChange = { [weak self] in
            self?.updateStatus()
        }
        fileList.contextMenu = makeContextMenu()
        bindFileList()
    }

    /// 숨김 파일 설정은 모든 탭이 같이 쓴다. 다른 탭에서 바꿔도 다시 읽는다.
    private func observeSettings() {
        settingsToken = NotificationCenter.default.addObserver(
            forName: BrowserSettings.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
    }

    private func makeButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.toolTip = tooltip
        return button
    }

    // MARK: - 탐색

    /// 현재 위치를 화면에 반영한다. `child`가 있으면 목록에서 그 항목을 선택한다.
    func showCurrentDirectory(selecting child: URL? = nil) {
        endSearchForNavigation()
        pendingSelection = nil
        let url = history.current
        pathBar.show(url)
        backButton.isEnabled = history.canGoBack
        forwardButton.isEnabled = history.canGoForward
        upButton.isEnabled = hasParent(url)
        onNavigate?(url)
        reload(selecting: child)
    }

    /// 목록을 백그라운드에서 읽는다. 읽는 동안 위치가 바뀌면 결과를 버린다.
    /// `child`가 있으면 읽은 뒤 그 항목을 선택한다.
    func reload(selecting child: URL? = nil) {
        guard !isShowingSearchResults else {
            refreshSearch()
            return
        }
        if let child {
            pendingSelection = ([child], false)
        }
        let url = history.current
        let includeHidden = settings.showHiddenFiles
        let loader = self.loader

        loadGeneration += 1
        let generation = loadGeneration

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try loader.load(url, includeHidden: includeHidden) }
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation else { return }
                self.apply(result, for: url)
            }
        }
    }

    private func apply(_ result: Result<[FileItem], Error>, for url: URL) {
        // 읽는 사이 검색 결과를 보여 주기 시작했으면 폴더 목록은 버린다.
        guard !isShowingSearchResults else { return }
        let isSameFolder = shownURL.map { $0.path == url.path } ?? false
        shownURL = url
        fileList.folderURL = url
        switch result {
        case .success(let items):
            fileList.show(items, keepingState: isSameFolder)
            applyPendingSelection()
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

    func updateStatus() {
        guard !isShowingSearchResults else {
            statusLabel.stringValue = searchStatusText
            return
        }
        let total = fileList.itemCount
        let selected = fileList.selectedItems.count
        statusLabel.stringValue = selected > 0 ? "\(total)개 중 \(selected)개 선택" : "\(total)개 항목"
    }

    func hasParent(_ url: URL) -> Bool {
        url.pathComponents.count > 1
    }
}
