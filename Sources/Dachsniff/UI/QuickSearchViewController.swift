import AppKit
import Quartz
import DachsniffCore

/// 퀵서치 창의 내용: 큰 검색 필드, 종류·정렬 줄, 결과 표, 상태 줄.
/// 입력할 때마다 `searchLatest`로 검색하고(앞 검색은 취소), 끝까지 내리면 다음 페이지를 붙인다.
/// 키 입력과 열기·보기 동작은 `QuickSearchViewController+Actions.swift`.
final class QuickSearchViewController: NSViewController {
    /// Esc 등으로 창을 닫을 때.
    var onClose: (() -> Void)?
    /// ⌘Return: 탐색 화면에서 보기(상위 폴더를 열고 그 항목을 선택). nil이면 Finder로 보여 준다.
    var onReveal: ((URL) -> Void)?
    /// 폴더에서 Return: 탐색 화면에서 그 폴더 열기. nil이면 `onReveal`과 같게 한다.
    var onOpenFolder: ((URL) -> Void)?

    let service: SearchIndexService
    let field = NSTextField()
    let results = QuickSearchResultsView()
    let previewService = PreviewService()
    let statusBar = QuickSearchStatusBar()
    private let filterBar = QuickSearchFilterBar()

    private let pageSize = 200
    private var totalCount = 0
    /// 다음 페이지의 시작 위치.
    private var nextOffset = 0
    private var isLoadingMore = false
    /// 진행 중인 검색. 검색어를 지우면 취소한다.
    private var currentSearch: SearchCancellation?
    /// 마지막으로 찾은 입력란의 글자.
    private var searchedText = ""
    private var typingObservation: NotificationObservation?
    /// 표의 결과가 지금 검색어의 것이 아닌 동안 참. 그동안 누른 Return은 `whenSearched`에 두었다가 결과가 오면 한다.
    private var isSearching = false
    private var whenSearched: ((QuickSearchViewController) -> Void)?
    private var statusObservation: Observation?
    private var lastSelection: String?
    private var lastChangeCount = 0
    /// 색인이 바뀌어 예약해 둔 새로 고침.
    private var pendingRefresh: DispatchWorkItem?
    private static let lastQueryKey = "quickSearchLastQuery"

    init(service: SearchIndexService) {
        self.service = service
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 화면

    override func loadView() {
        let root = QuickSearchBackgroundView(frame: NSRect(x: 0, y: 0, width: 780, height: 470))

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        icon.contentTintColor = Theme.indicator

        field.font = .systemFont(ofSize: 21, weight: .regular)
        field.placeholderString = "파일 이름 검색"
        field.setAccessibilityLabel("파일 이름 검색")
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.delegate = self
        field.stringValue = AppStorage.defaults.string(forKey: Self.lastQueryKey) ?? ""
        searchedText = field.stringValue
        // `controlTextDidChange`는 확정된 글자만 알릴 수 있어 조합 중인 한글도 지켜본다(`LiveSearchField`와 같다).
        typingObservation = NotificationObservation(name: NSTextView.didChangeSelectionNotification, object: nil) { [weak self] in
            self?.searchTypedText()
        }

        let header = NSStackView(views: [icon, field])
        header.orientation = .horizontal
        header.spacing = 10
        header.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        let surface = ChromeSurface(style: .field)
        surface.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(surface)

        let stack = NSStackView(views: [header, filterBar, results, statusBar])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 10, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20).isActive = true
        }
        Theme.roundContent(results)
        results.setContentHuggingPriority(.init(1), for: .vertical)
        results.setContentCompressionResistancePriority(.init(1), for: .vertical)
        NSLayoutConstraint.activate([
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            surface.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            surface.topAnchor.constraint(equalTo: header.topAnchor),
            surface.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            results.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
        view = root

        filterBar.onChange = { [weak self] in self?.runSearch() }
        results.onNeedsMore = { [weak self] in self?.loadMore() }
        results.onOpen = { [weak self] in self?.openSelection() }
        results.onKey = { [weak self] event in self?.handleTableKey(event) ?? false }
        results.onSelectionChange = { [weak self] in self?.previewService.refresh() }
        previewService.urlsProvider = { [weak self] in self?.results.selectedHits.map(\.url) ?? [] }
        previewService.keyHandler = { [weak self] event in self?.handlePreviewKey(event) ?? false }
    }

    /// 창을 띄울 때. 필드에 포커스를 주고 지난 검색어를 모두 선택해 바로 새로 칠 수 있게 하며, 결과를 새로 고친다.
    func prepareForShow() {
        if statusObservation == nil {
            statusObservation = service.observeStatus { [weak self] status in self?.statusChanged(status) }
        }
        view.window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
        runSearch(keepingSelection: true)
    }

    /// 색인은 트리에서도 쓰므로 유지한다. 닫힌 창의 검색·알림과 누적된 결과 페이지만 정리한다.
    func prepareForClose() {
        guard statusObservation != nil else { return }
        statusObservation = nil
        cancelRefresh()
        currentSearch?.cancel()
        currentSearch = nil
        isSearching = false
        whenSearched = nil
        lastSelection = results.selectedHit?.path
        totalCount = 0
        nextOffset = 0
        isLoadingMore = false
        results.show([], highlighting: "")
    }

    /// 검색어를 바꾸고 검색한다(통합·스냅샷용).
    func setQuery(_ text: String) {
        field.stringValue = text
        runSearch()
    }

    // MARK: - 검색

    /// 입력란의 글자가 마지막으로 찾은 것과 다르면 찾는다.
    private func searchTypedText() {
        guard let text = field.currentEditor()?.string, text != searchedText else { return }
        runSearch()
    }

    private var trimmedText: String {
        field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func query(offset: Int) -> SearchQuery {
        SearchQuery(
            text: trimmedText,
            kind: filterBar.kind,
            includeHidden: BrowserSettings().showHiddenFiles,
            sort: filterBar.sort,
            offset: offset,
            limit: pageSize
        )
    }

    /// 첫 페이지부터 다시 찾는다. `keepingSelection`이면 선택했던 항목이 남아 있을 때 그대로 둔다.
    func runSearch(keepingSelection: Bool = false) {
        cancelRefresh()
        searchedText = field.stringValue
        AppStorage.defaults.set(searchedText, forKey: Self.lastQueryKey)
        isLoadingMore = false
        let text = trimmedText
        if !keepingSelection { whenSearched = nil }
        guard !text.isEmpty else {
            isSearching = false
            // 빈 검색어로는 엔진에 묻지 않는다(전체 목록이 된다). 진행 중인 검색만 취소한다.
            currentSearch?.cancel()
            totalCount = 0
            nextOffset = 0
            results.show([], highlighting: "")
            statusBar.show(totalCount: nil, elapsed: nil)
            return
        }
        if !keepingSelection { isSearching = true }
        let previous = keepingSelection ? lastSelection : nil
        lastSelection = nil
        currentSearch = service.searchLatest(query(offset: 0)) { [weak self] page in
            guard let self else { return }
            self.totalCount = page.totalCount
            self.nextOffset = page.hits.isEmpty ? page.totalCount : page.offset + page.hits.count
            // 찾는 사이 고른 것까지 지키도록 선택은 결과가 온 지금 읽는다.
            let selected = keepingSelection ? self.results.selectedHits.map(\.path) : []
            self.results.show(page.hits, highlighting: text, keeping: selected.isEmpty ? previous.map { [$0] } ?? [] : Set(selected))
            self.statusBar.show(totalCount: page.totalCount, elapsed: page.elapsed)
            self.previewService.refresh()
            self.isSearching = false
            let action = self.whenSearched
            self.whenSearched = nil
            action?(self)
        }
    }

    /// 빨리 치고 Return을 누르면 앞 검색어의 결과가 열리지 않게, 찾는 중이면 끝난 뒤에 한다.
    func afterCurrentSearch(_ action: @escaping (QuickSearchViewController) -> Void) {
        if isSearching {
            whenSearched = action
        } else {
            action(self)
        }
    }

    /// 다음 페이지를 붙인다. 이미 다 받았거나 받는 중이면 아무 일도 하지 않는다.
    private func loadMore() {
        // 새 검색어를 찾는 중이면 붙일 앞 페이지가 곧 바뀐다. 여기서 물으면 그 검색을 취소하게 된다.
        guard !isSearching, !isLoadingMore, nextOffset < totalCount, !trimmedText.isEmpty else { return }
        isLoadingMore = true
        currentSearch = service.searchLatest(query(offset: nextOffset)) { [weak self] page in
            guard let self else { return }
            self.isLoadingMore = false
            self.totalCount = page.totalCount
            self.nextOffset = page.hits.isEmpty ? page.totalCount : page.offset + page.hits.count
            self.results.append(page.hits)
        }
    }

    // MARK: - 색인 상태

    private func statusChanged(_ status: SearchIndexService.Status) {
        statusBar.show(status, volumeName: service.volumeDisplayName(forPath:))
        guard status.changeCount != lastChangeCount else { return }
        lastChangeCount = status.changeCount
        // 색인 중에는 알림이 쉬지 않고 온다. 올 때마다 다시 미루면 끝날 때까지 새로 고치지 못한다.
        guard pendingRefresh == nil else { return }
        let refresh = DispatchWorkItem { [weak self] in self?.refreshResults() }
        pendingRefresh = refresh
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: refresh)
    }

    /// 창이 떠 있고 첫 페이지만 보는 중일 때 같은 검색어로 다시 찾는다. 더 내려 본 목록은 첫 페이지로 되돌리지 않는다.
    private func refreshResults() {
        pendingRefresh = nil
        guard view.window?.isVisible == true, !trimmedText.isEmpty, !isLoadingMore, results.hits.count <= pageSize else { return }
        runSearch(keepingSelection: true)
    }

    private func cancelRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
    }

    // MARK: - Quick Look

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        previewService.attach(to: panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        previewService.detach(from: panel)
    }
}

/// 창 배경. 내용 뷰가 직접 칠해 두어야 스냅샷(`cacheDisplay`)에도 배경이 담긴다.
private final class QuickSearchBackgroundView: NSView {
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Theme.surface.cgColor
    }
}

// MARK: - NSTextFieldDelegate

extension QuickSearchViewController: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        searchTypedText()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        handleFieldCommand(commandSelector)
    }
}
