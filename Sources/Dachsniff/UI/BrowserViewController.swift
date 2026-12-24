import AppKit
import DachsniffCore

/// 탐색 화면 하나(경로 바 + 보기 방식 화면 + 미리보기 패널 + 상태 표시)의 조율. 창의 탭 하나가 이 컨트롤러 하나다.
///
/// 탭·분할·즐겨찾기는 모른다. 그런 요청은 `onXxx` 콜백으로 창에 넘긴다.
/// 화면(목록·아이콘·컬럼·갤러리)과는 `PaneContentView` 계약으로만 이야기한다(컬럼 보기는 `ColumnNavigatingView`도).
/// 메뉴·버튼 액션은 `+Actions.swift`, 파일 작업 명령은 `+FileCommands.swift`,
/// 파일 작업 연결(작업 뒤 다시 읽기·선택, 끌어 놓기)은 `+FileOperations.swift`,
/// 칸 안 검색(⌘F)은 `+Search.swift`와 `PaneSearchController`, 보기 방식·폴더별 보기 기억은 `+ViewMode.swift`,
/// 보기 메뉴는 `+ViewMenu.swift`, 폴더 읽기와 실시간 갱신은 `+Loading.swift`, 화면 영역과 미리보기 패널은 `BrowserContentController`에 있다.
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
    /// 마운트된 볼륨(꺼내기 메뉴). 창이 넣는다.
    var volumeProvider: (() -> [VolumeInfo])?

    let pathBar = PathBarController()
    /// 칸의 파일 조작 연결. 보기 방식을 바꿔도 같은 것을 새 화면에 넘긴다.
    let interactions = FileItemInteractions()
    lazy var content = BrowserContentController(interactions: interactions)
    /// 맨 아래 줄. 왼쪽 문구(`statusLabel`)는 오류 알림에도 쓴다.
    let statusBar = BrowserStatusBar()
    var statusLabel: NSTextField { statusBar.itemsLabel }
    /// 이 탭의 칸 안 검색(막대, 결과).
    let search = PaneSearchController()
    var folderFilter: FolderFilterBar?
    let header = NSStackView()
    /// 보고 있는 폴더(컬럼 보기면 보이는 모든 컬럼)의 실시간 갱신.
    let watcher = FolderWatchController()

    let loader = DirectoryLoader()
    /// 색인으로 센 폴더 크기가 새로 나오면 보이는 폴더의 크기를 다시 채운다(`+Loading`).
    var folderSizeObservation: Observation?
    var displayedSizePath: String?
    var deferredFolderSizes = false
    /// 가려진 탭이 미룬 목록 갱신. 다시 보일 때 한다(`+Loading`).
    var deferredListing = false
    let launcher = ExternalLauncher()
    let settings = BrowserSettings()
    /// 앱 전체의 폴더별 보기 기억.
    var folderSettings = FolderViewSettings.shared

    var history: NavigationHistory
    /// 목록을 읽은 뒤 되돌릴 스크롤·선택·펼침. 그 전에 사용자가 다른 것을 골랐으면(`isWanted`) 버린다.
    var pendingPosition: (position: NavigationHistory.Position, isWanted: () -> Bool)?
    var loadGeneration = 0
    var folderLoad: SearchCancellation?

    deinit { folderLoad?.cancel() }
    /// 폴더 전체를 읽는 중인지. 그동안 온 실시간 변경은 `changeWhileLoading`에 모아 읽은 뒤에 반영한다.
    var isLoadingFolder = false
    var reloadsAfterLoad = false
    var changeWhileLoading: DirectoryWatcher.Change?
    /// 바뀐 항목만 다시 읽는 큐. 폴더마다 새로 만들어 멈춘 볼륨의 읽기가 다음 폴더를 막지 않게 한다.
    var patchQueue = DispatchQueue(label: "Dachsniff.FolderPatch", qos: .userInitiated)
    var observations: [Any] = []

    /// 지금 적용한 보기 설정과, 그 설정이 속한 폴더(이 폴더에 기억한다). 다른 곳으로 이동하거나 보기 방식을 바꾸면
    /// 현재 폴더가 되고, 컬럼 보기 안에서 컬럼을 따라 들어갈 때는 그대로다.
    var viewSettings = ViewSettings.standard
    lazy var settingsFolder: URL = history.current

    /// 앱 전체의 파일 작업 창구. 창이 탐색 화면을 만들 때 넣는다. 없으면 파일 작업 메뉴가 꺼진다.
    var fileOperations: FileOperationCoordinator? {
        didSet { observeFileOperations() }
    }
    var fileObservations: [Any] = []
    /// 앱 전체의 퀵서치 색인. 칸 안 검색이 이름 결과를 바로 보여 주는 데 쓴다. 없으면 Spotlight만 쓴다.
    var searchIndex: SearchIndexService? {
        get { search.searchIndex }
        set {
            search.searchIndex = newValue
            folderSizeObservation = newValue?.folderSizes.observe { [weak self] in self?.refreshFolderSizes(changed: $0) }
        }
    }
    /// 다음에 목록을 읽은 뒤 선택할 항목(작업 결과, 상위로 올라간 뒤의 원래 폴더 등).
    /// 목록에 나타날 때까지 유지하고, 다른 폴더로 가거나 그 사이 사용자가 다른 것을 고르면(`isWanted`) 버린다.
    var pendingSelection: (urls: [URL], rename: Bool, isWanted: () -> Bool)?
    /// 마지막으로 화면에 반영한 폴더 목록. 같은 폴더를 다시 읽으면 선택과 스크롤 위치를 지키고, 실시간 갱신이 고친다.
    var shownFolder: (url: URL, items: [FileItem])?
    /// 보고 있는 폴더를 읽지 못한 이유(컬럼 보기는 컬럼이 갖는다). 다시 읽으면 바뀐다.
    var folderError: Error?
    /// 작업이 끝나거나 폴더를 열면서 이 화면이 스스로 고른 항목의 경로. 사용자가 고른 것과 구분한다(`+FileOperations`).
    var resultSelection: Set<String> = []

    private(set) lazy var toolbar = BrowserToolbar(
        target: self, pathBar: pathBar.view, back: #selector(goBack(_:)), forward: #selector(goForward(_:)),
        up: #selector(goUp(_:)), preview: #selector(togglePreviewPane(_:)),
        terminal: #selector(openTerminalHere(_:)), share: #selector(shareFromToolbar(_:)),
        search: #selector(toggleSearchFromToolbar(_:)))
    /// 문맥 메뉴(열릴 때마다 대상에 맞춰 다시 채운다). 모든 보기 방식이 같은 메뉴를 쓴다.
    private(set) lazy var contextMenuController = FileContextMenu(browser: self)
    /// 시스템 서비스 메뉴에 선택한 파일을 내준다(`validRequestor`).
    private(set) lazy var servicesProvider = FileServicesProvider { [weak self] in
        self?.activeView.selectedItems.map(\.url) ?? []
    }

    init(startURL: URL) {
        history = NavigationHistory(start: startURL.standardizedFileURL)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    // MARK: - 외부 인터페이스

    /// 지금 보여 주는 폴더.
    var currentURL: URL { history.current }

    /// 지금 보기 방식의 화면.
    var activeView: PaneContentView { content.activeView }

    /// 컬럼 보기일 때 그 화면.
    var columnView: ColumnNavigatingView? { activeView as? ColumnNavigatingView }

    /// 다른 폴더로 이동한다(사이드바 클릭 등). 이력에 남는다.
    func navigate(to url: URL) {
        visitDirectory(url.standardizedFileURL)
        showCurrentDirectory()
    }

    /// 글자를 편집하는 중인지(경로 입력, 이름 변경). 그동안 ⌘Z·⌘X 등은 글자 편집이 받는다.
    var isEditingText: Bool {
        view.window?.firstResponder is NSText
    }

    /// 글자를 편집하는 동안에는 실행 취소·복귀를 창(글자 편집의 실행 취소)에 넘긴다.
    /// 오려두기·복사하기·붙여넣기는 입력란이 응답자 체인에서 먼저 받는다.
    override func responds(to aSelector: Selector!) -> Bool {
        // 손쉬운 사용은 NULL 셀렉터로 물을 수 있어서 강제로 풀지 않는다.
        if let aSelector, Self.textEditingActions.contains(aSelector), isEditingText {
            return false
        }
        return super.responds(to: aSelector)
    }

    private static let textEditingActions: Set<Selector> = [#selector(BrowserViewController.undo(_:)), #selector(BrowserViewController.redo(_:))]

    /// 지금 화면에 키보드 포커스를 준다.
    func focus() {
        activeView.focus()
    }

    // MARK: - 뷰 구성

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 640))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(pathBar)
        addChild(content)
        layoutContents()
        bindChildren()
        configureSearch()
        observeSettings()
        showCurrentDirectory()
    }

    private func layoutContents() {
        // 경로 줄 아래에 검색 막대(⌘F)가 내려온다. 숨긴 막대는 쌓인 뷰가 자리를 접는다.
        header.addArrangedSubview(toolbar.view)
        header.addArrangedSubview(search.bar)
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 0
        header.setHuggingPriority(.defaultHigh, for: .vertical)
        for row in header.arrangedSubviews {
            row.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        }

        let contentView = content.view
        Theme.roundContent(contentView)
        for subview in [header, contentView, statusBar] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            contentView.topAnchor.constraint(equalTo: header.bottomAnchor),
            contentView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            contentView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            statusBar.topAnchor.constraint(equalTo: contentView.bottomAnchor),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func bindChildren() {
        pathBar.onSelect = { [weak self] url in
            self?.navigate(to: url)
        }
        pathBar.onSubmit = { [weak self] target in
            if let file = target.file { self?.reveal([file]) } else { self?.navigate(to: target.folder) }
        }
        pathBar.onSubmitFailure = { [weak self] in self?.statusLabel.stringValue = $0.localizedDescription }
        pathBar.onFinishEditing = { [weak self] in
            self?.focus()
        }
        toolbar.onModeChange = { [weak self] mode in
            self?.changeViewSettings { $0.mode = mode }
        }
        bindHistoryMenus()
        bindInteractions()
        interactions.decorations.onUpdate = { [weak self] keys in
            self?.activeView.refreshDecorations(keys)
        }
        bindContentView(activeView)
        watcher.onChange = { [weak self] folder, change in
            self?.folderDidChange(folder, change)
        }
    }

    /// 숨김 파일 설정은 모든 탭이 같이 쓴다. 다른 탭에서 바꿔도 다시 읽는다. 폴더별 보기 기억이 바뀌면 다시 맞춘다.
    private func observeSettings() {
        observations = [
            NotificationObservation(name: BrowserSettings.didChangeNotification, object: nil) { [weak self] in
                self?.hiddenFilesSettingDidChange()
            },
            NotificationObservation(name: FolderViewSettings.didChangeNotification, object: nil) { [weak self] in
                self?.storedViewSettingsDidChange()
            },
            // 늦게 읽힌 목록 아이콘(멈췄던 항목)을 보이는 칸에 넣는다.
            MetadataLookup.icons.observe { [weak self] keys in
                self?.activeView.refreshDecorations(keys)
            },
        ]
    }

    // MARK: - 탐색

    /// 현재 위치를 화면에 반영한다. `child`가 있으면 목록에서 그 항목을 선택한다.
    /// 그 폴더에 기억한 보기 설정(없으면 기본)을 적용한다. 컬럼 보기 안에서의 이동(보이는 컬럼이나 가장 깊은 컬럼의
    /// 하위 폴더로: 폴더 열기, 위로, 뒤로)은 컬럼 줄만 맞추고 설정은 그대로 둔다.
    func showCurrentDirectory(selecting child: URL? = nil, restoring position: NavigationHistory.Position? = nil) {
        (activeView as? FileListViewController)?.cancelSizeRequest()
        interactions.renameController.endWithoutAsking()
        let url = history.current
        let staysInColumns = isWithinColumns(url)
        endSearchForNavigation()
        pendingSelection = nil
        pendingPosition = position.map { ($0, selectionGuard()) }
        pathBar.show(url)
        updateNavigationButtons()
        onNavigate?(url)
        if !staysInColumns {
            interactions.decorations.reset()
            loadViewSettings(for: url)
        }
        reload(selecting: child)
        updatePreviewPane()
    }

    func updateNavigationButtons() {
        toolbar.updateNavigation(canGoBack: canGoBack, canGoForward: history.canGoForward, canGoUp: hasParent(currentURL))
    }

    /// 지금 폴더를 다시 읽는다. 검색 결과면 같은 조건으로 다시 묻고, 컬럼 보기면 컬럼을 맞춘다.
    /// `child`가 있으면 읽은 뒤 그 항목을 선택한다.
    func reload(selecting child: URL? = nil) {
        statusBar.loadVolume(for: currentURL)
        guard !isShowingSearchResults else {
            refreshSearch()
            return
        }
        if let child {
            pendingSelection = ([child], false, selectionGuard())
        }
        if columnView != nil {
            reloadColumns()
        } else {
            if let list = activeView as? FileListViewController, shownFolder?.url.path == currentURL.path {
                for folder in list.expandedFolders { list.reloadChild(folder, restarting: true) }
            }
            loadFolder()
        }
    }
}
