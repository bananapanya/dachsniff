import AppKit
import FinderPlusCore

// MARK: - 칸 안 검색 (⌘F)
//
// - ⌘F: 경로 줄 아래에 검색 막대가 내려온다. 검색어가 비어 있으면 폴더 목록 그대로다.
// - 검색어가 있으면 결과 모드: 목록이 폴더 내용 대신 결과를 찾는 대로 보여 주고, 상태 줄이 찾은 수와 선택한 항목의 위치를 적는다.
//   선택 기반 명령(열기, 훑어보기, 파일 작업, 경로 복사, Finder에서 보기)은 결과 항목에 한다.
//   "지금 폴더"가 대상인 명령(붙여넣기, 새 폴더, 목록 빈 곳에 놓기)은 꺼진다.
// - 폴더를 열거나 다른 곳으로 가면 검색이 끝난다. Esc·닫기 단추·뒤로는 폴더 목록과 그 전 선택으로 돌아간다.
// - 검색 상태는 탭마다(이 컨트롤러마다) 따로다.

extension BrowserViewController {
    /// 결과 모드인지(목록이 검색 결과를 보여 주는 중).
    var isShowingSearchResults: Bool { search.isShowingResults }

    /// 검색 막대가 보이는지(검색어가 비어 있어도).
    var isSearchBarVisible: Bool { !search.bar.isHidden }

    func configureSearch() {
        search.bar.isHidden = true
        search.bar.onChange = { [weak self] criteria in self?.searchCriteriaChanged(criteria) }
        search.bar.onSubmit = { [weak self] _ in self?.focusSearchResults() }
        search.bar.onMoveDown = { [weak self] in self?.focusSearchResults() }
        search.bar.onClose = { [weak self] in self?.closeSearch() }
        search.onChange = { [weak self] reset in self?.searchResultsChanged(reset: reset) }
        fileList.onCancel = { [weak self] in
            guard let self, self.isSearchBarVisible else { return false }
            self.closeSearch()
            return true
        }
    }

    // MARK: - 메뉴 액션

    /// ⌘F. 막대가 없으면 내리고, 있으면 검색 필드로 포커스를 옮긴다.
    @objc func findInPane(_ sender: Any?) {
        search.bar.currentFolderName = FileManager.default.displayName(atPath: currentURL.path)
        setSearchBarVisible(true, animated: true)
        search.bar.focus()
    }

    /// 결과 항목의 상위 폴더로 가서 그 항목을 선택한다(Finder의 "상위 폴더에서 보기"). 검색은 끝난다.
    @objc func revealInEnclosingFolder(_ sender: Any?) {
        let urls = fileList.actionItems.map(\.url)
        guard !urls.isEmpty else { return }
        reveal(urls)
        focus()
    }

    /// 검색을 닫고 폴더 목록과 그 전 선택으로 돌아간다(Esc, 닫기 단추, 뒤로).
    func closeSearch() {
        let hadFocusInBar = isFirstResponderInSearchBar
        leaveSearchResults()
        setSearchBarVisible(false, animated: true)
        if hadFocusInBar || view.window?.firstResponder == nil || view.window?.firstResponder === view.window {
            focus()
        }
    }

    // MARK: - 다른 곳에서 부르는 것

    /// `urls`의 첫 항목이 있는 폴더로 가서, 그 폴더에 있는 항목들을 선택한다(퀵서치의 ⌘Return, 상위 폴더에서 보기).
    func reveal(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let parent = first.deletingLastPathComponent().standardizedFileURL
        history.visit(parent)
        showCurrentDirectory(selecting: first)
        let siblings = urls.filter { $0.deletingLastPathComponent().standardizedFileURL.path == parent.path }
        if siblings.count > 1 { pendingSelection = (siblings, false) }
    }

    /// 다른 곳으로 갈 때(`showCurrentDirectory`) 부른다. 선택을 되돌리지 않고 검색을 끝낸다.
    func endSearchForNavigation() {
        guard isSearchBarVisible || isShowingSearchResults else { return }
        let hadFocusInBar = isFirstResponderInSearchBar
        search.stop()
        search.savedSelection = []
        fileList.showsItemLocations = false
        setSearchBarVisible(false, animated: false)
        if hadFocusInBar { focus() }
    }

    /// 결과 모드에서 목록을 다시 읽는 대신(⌘R, 숨김 파일 설정, 끌어 간 항목이 옮겨짐) 같은 조건으로 다시 묻는다.
    func refreshSearch() {
        search.refresh(includeHidden: settings.showHiddenFiles)
    }

    /// 결과 모드에서 이 화면이 시작한 작업의 결과를 결과에 더하고 선택한다.
    func selectSearchResults(_ urls: [URL], rename: Bool) {
        search.add(urls) { [weak self] shown in
            guard let self, !shown.isEmpty else { return }
            self.fileList.select(shown)
            if rename, let first = shown.first { self.fileList.beginRenaming(first) }
        }
    }

    /// 결과 모드의 상태 줄: 찾은 수, 진행, 선택한 항목의 위치.
    var searchStatusText: String {
        let selected = fileList.selectedItems
        let location = selected.count == 1 ? selected.first.map { item in
            PaneSearchStatusText.location(
                ofParent: item.url.deletingLastPathComponent().standardized.path,
                basePaths: search.scopePaths,
                home: FileManager.default.homeDirectoryForCurrentUser.path
            )
        } : nil
        return PaneSearchStatusText.withSelection(search.summary, selectedCount: selected.count, location: location)
    }

    // MARK: - 내부

    private func searchCriteriaChanged(_ criteria: SearchBarView.Criteria) {
        let request = PaneSearchRequest(
            text: criteria.text,
            scope: criteria.scope == .thisMac ? .thisMac : .folder(currentURL),
            includesContent: criteria.includesContent
        )
        guard !request.isEmpty else {
            leaveSearchResults()
            return
        }
        if !isShowingSearchResults {
            search.savedSelection = fileList.selectedItems.map(\.url)
            fileList.folderURL = nil      // 목록 빈 곳에 놓기를 끈다.
            fileList.showsItemLocations = true
        }
        search.start(request, includeHidden: settings.showHiddenFiles)
    }

    /// 결과 모드를 끝내고 폴더 목록을 다시 읽어 그 전 선택을 되돌린다. 막대는 그대로 둔다.
    private func leaveSearchResults() {
        guard isShowingSearchResults else { return }
        let selection = search.savedSelection
        search.stop()
        search.savedSelection = []
        fileList.showsItemLocations = false
        fileList.show([])
        pendingSelection = selection.isEmpty ? nil : (selection, false)
        reload()
    }

    private func searchResultsChanged(reset: Bool) {
        guard isShowingSearchResults else { return }
        fileList.show(search.results.items, keepingState: !reset)
        updateStatus()
    }

    /// Return·↓: 결과 목록으로 포커스를 옮기고, 고른 것이 없으면 첫 행을 고른다.
    private func focusSearchResults() {
        guard isShowingSearchResults, fileList.itemCount > 0 else { return }
        focus()
        if fileList.selectedItems.isEmpty {
            fileList.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            fileList.tableView.scrollRowToVisible(0)
        }
    }

    private var isFirstResponderInSearchBar: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: search.bar)
            || ((responder as? NSTextView)?.delegate as? NSView)?.isDescendant(of: search.bar) == true
    }

    /// 막대를 내리거나 올린다. 쌓인 뷰가 숨긴 막대의 자리를 접으므로, 레이아웃을 애니메이션하면 미끄러지듯 보인다.
    private func setSearchBarVisible(_ visible: Bool, animated: Bool) {
        guard search.bar.isHidden == visible else { return }
        guard animated, view.window != nil, !DebugSnapshot.isActive else {
            search.bar.isHidden = !visible
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.allowsImplicitAnimation = true
            search.bar.isHidden = !visible
            view.layoutSubtreeIfNeeded()
        }
    }
}
