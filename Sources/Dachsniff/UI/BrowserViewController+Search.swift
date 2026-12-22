import AppKit
import DachsniffCore

// MARK: - 칸 안 검색 (⌘F)
//
// - ⌘F: 경로 줄 아래에 검색 막대가 내려온다. 검색어가 비어 있으면 폴더 목록 그대로다.
// - 검색어가 있으면 결과 모드: 목록이 폴더 내용 대신 결과를 찾는 대로 보여 주고, 상태 줄이 찾은 수와 선택한 항목의 위치를 적는다.
//   선택 기반 명령(열기, 훑어보기, 파일 작업, 경로 복사, Finder에서 보기)은 결과 항목에 한다.
//   "지금 폴더"가 대상인 명령(붙여넣기, 새 폴더, 목록 빈 곳에 놓기)은 꺼진다.
// - 폴더를 열거나 다른 곳으로 가면 검색이 끝난다. Esc·닫기 단추·뒤로는 폴더 목록의 그 전 모습(선택, 스크롤, 펼친 폴더)으로 돌아간다.
// - 검색 상태는 탭마다(이 컨트롤러마다) 따로다.

extension BrowserViewController {
    /// 결과 모드인지(목록이 검색 결과를 보여 주는 중).
    var isShowingSearchResults: Bool { search.isShowingResults }

    /// 검색 막대가 보이는지(검색어가 비어 있어도).
    var isSearchBarVisible: Bool { !search.bar.isHidden }

    func configureSearch() {
        search.bar.isHidden = true
        search.bar.onChange = { [weak self] criteria in
            guard self?.isSearchBarVisible == true else { return }
            self?.searchCriteriaChanged(criteria)
        }
        search.bar.onSubmit = { [weak self] _ in self?.focusSearchResults() }
        search.bar.onMoveDown = { [weak self] in self?.focusSearchResults() }
        search.bar.onSave = { [weak self] in self?.saveSmartFolder() }
        search.bar.onClose = { [weak self] in self?.closeSearch() }
        search.onChange = { [weak self] reset in self?.searchResultsChanged(reset: reset) }
    }

    /// 화면에서 Esc: 검색 막대가 떠 있으면 검색을 닫는다. 처리했으면 true.
    func cancelFromContent() -> Bool {
        if folderFilter != nil {
            closeFolderFilter()
            return true
        }
        guard isSearchBarVisible else { return false }
        closeSearch()
        return true
    }

    // MARK: - 메뉴 액션

    /// ⌘F. 막대가 없으면 내리고, 있으면 검색 필드로 포커스를 옮긴다.
    @objc func findInPane(_ sender: Any?) {
        closeFolderFilter()
        search.bar.currentFolderName = FolderDisplayCache.shared.name(for: currentURL)
        setSearchBarVisible(true, animated: true)
        search.bar.focus()
    }

    /// 위쪽 줄의 검색 단추. 막대가 없으면 ⌘F처럼 내리고, 있으면 닫는다.
    @objc func toggleSearchFromToolbar(_ sender: Any?) {
        if isSearchBarVisible {
            closeSearch()
        } else {
            findInPane(sender)
        }
    }

    /// 결과 항목의 상위 폴더로 가서 그 항목을 선택한다(Finder의 "상위 폴더에서 보기"). 검색은 끝난다.
    @objc func revealInEnclosingFolder(_ sender: Any?) {
        let urls = activeView.actionItems.map(\.url)
        guard !urls.isEmpty else { return }
        reveal(urls)
        focus()
    }

    /// 사이드바의 태그를 눌렀을 때: 이 Mac에서 그 태그가 붙은 항목을 결과 모드로 보여 준다(Spotlight `kMDItemUserTags`).
    /// 막대에 "태그: 이름"이 보이고, 낱말을 더 넣으면 둘 다 맞는 항목만 남는다. 닫으면 폴더 목록으로 돌아간다.
    func showItems(taggedWith tag: FinderTag) {
        closeFolderFilter()
        search.bar.currentFolderName = FolderDisplayCache.shared.name(for: currentURL)
        search.bar.filterTag = tag
        search.bar.criteria = SearchBarView.Criteria(text: "", scope: .thisMac, includesContent: false)
        setSearchBarVisible(true, animated: false)
        searchCriteriaChanged(search.bar.criteria)
        focus()
    }

    /// 검색을 닫고 폴더 목록으로 돌아간다(Esc, 닫기 단추, 뒤로).
    func closeSearch() {
        let hadFocusInBar = search.bar.containsFirstResponder
        search.bar.filterTag = nil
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
        visitDirectory(parent)
        showCurrentDirectory(selecting: first)
        let siblings = urls.filter { $0.deletingLastPathComponent().standardizedFileURL.path == parent.path }
        guard siblings.count > 1 else { return }
        pendingSelection = (siblings, false, pendingSelection?.isWanted ?? selectionGuard())
        applyPendingSelection()
    }

    /// 다른 곳으로 갈 때(`showCurrentDirectory`) 부른다. 선택을 되돌리지 않고 검색을 끝낸다.
    func endSearchForNavigation() {
        closeFolderFilter(restoreSelection: false)
        guard isSearchBarVisible || isShowingSearchResults else { return }
        let hadFocusInBar = search.bar.containsFirstResponder
        let wasShowingResults = isShowingSearchResults
        search.stop()
        search.savedSelection = []
        search.bar.filterTag = nil
        activeView.showsItemLocations = false
        setSearchBarVisible(false, animated: false)
        // 컬럼 보기가 결과를 목록으로 보여 주던 중이면 컬럼으로 돌린다(이어서 이동한 폴더를 읽는다).
        if wasShowingResults { syncContentMode(populate: false) }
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
            self.activeView.select(shown)
            self.resultSelection = Set(shown.map(\.path))
            if rename, let first = shown.first { self.activeView.beginRenaming(first) }
        }
    }

    /// 결과 모드의 상태 줄: 찾은 수, 진행, 선택한 항목의 위치.
    func searchStatusText(selected: [FileItem]) -> String {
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

    private func saveSmartFolder() {
        let request = searchRequest(search.bar.criteria)
        guard !request.isEmpty, let window = view.window else {
            search.bar.statusText = "검색 조건을 입력하세요"
            return
        }
        let suggestion = request.text.isEmpty ? request.tag?.name ?? "" : request.text
        NamePrompt.show(in: window, title: "스마트 폴더로 저장", suggestion: suggestion) { name in
            guard let folder = SmartFolder(name: name, request: request) else { return NSSound.beep() }
            BrowserLibrary.shared.save(folder)
        }
    }

    func openSmartFolder(_ smart: SmartFolder) {
        closeFolderFilter()
        if let folder = smart.folder, folder.path != currentURL.path { navigate(to: folder) }
        search.bar.currentFolderName = FolderDisplayCache.shared.name(for: currentURL)
        search.bar.filterTag = smart.tag
        search.bar.criteria = .init(text: smart.text, scope: smart.folder == nil ? .thisMac : .currentFolder,
                                    includesContent: smart.includesContent)
        setSearchBarVisible(true, animated: false)
        searchCriteriaChanged(search.bar.criteria)
        focus()
    }

    private func searchRequest(_ criteria: SearchBarView.Criteria) -> PaneSearchRequest {
        PaneSearchRequest(
            text: criteria.text,
            scope: criteria.scope == .thisMac ? .thisMac : .folder(currentURL),
            includesContent: criteria.includesContent,
            tag: search.bar.filterTag
        )
    }

    private func searchCriteriaChanged(_ criteria: SearchBarView.Criteria) {
        let request = searchRequest(criteria)
        guard !request.isEmpty else {
            leaveSearchResults()
            return
        }
        // Return은 입력이 멎었을 때 이미 시작한 검색을 다시 알린다. 결과를 비우고 처음부터 찾지 않는다.
        guard search.request != request else { return }
        let wasShowingResults = isShowingSearchResults
        if !wasShowingResults {
            rememberPosition()
            pendingPosition = nil
            search.savedSelection = activeView.selectedItems.map(\.url)
            discardFolderListing()
            interactions.folderURL = nil      // 빈 곳에 놓기를 끈다.
            activeView.showsItemLocations = true
        }
        search.start(request, includeHidden: settings.showHiddenFiles)
        if !wasShowingResults {
            // 컬럼 보기는 결과를 목록으로 보여 준다. 결과 모드에서는 폴더를 지켜보지 않는다.
            syncContentMode(populate: true)
            updateWatchedFolders()
        }
    }

    /// 결과 모드를 끝내고 폴더 목록을 다시 읽어 그 전의 선택, 스크롤, 펼친 폴더를 되돌린다. 막대는 그대로 둔다.
    private func leaveSearchResults() {
        guard isShowingSearchResults else { return }
        let selection = search.savedSelection
        search.stop()
        search.savedSelection = []
        activeView.showsItemLocations = false
        if let position = history.position, selection.count <= NavigationHistory.Position.selectionLimit {
            pendingPosition = (position, selectionGuard())
        } else {
            pendingSelection = selection.isEmpty ? nil : (selection, false, selectionGuard())
        }
        if ViewModeSwitch.effectiveMode(viewSettings.mode, isShowingSearchResults: false) != content.mode {
            syncContentMode(populate: false)
        } else {
            activeView.show([], keepingState: false)
        }
        shownFolder = nil
        reload()
    }

    private func searchResultsChanged(reset: Bool) {
        // 컬럼 보기는 곧 목록으로 바뀐다(`searchCriteriaChanged`). 컬럼에 결과를 넣지 않는다.
        guard isShowingSearchResults, columnView == nil else { return }
        activeView.show(search.results.items, keepingState: !reset)
        updateStatus()
        if search.focusesFirstResult, search.results.count > 0 {
            search.focusesFirstResult = false
            if search.bar.containsFirstResponder { focusSearchResults() }
        }
    }

    /// Return·↓: 결과 목록으로 포커스를 옮기고, 고른 것이 없으면 첫 행을 고른다. 결과가 아직 없으면 올 때까지 기다린다.
    private func focusSearchResults() {
        guard isShowingSearchResults else { return }
        guard let first = activeView.items.first else {
            search.focusesFirstResult = true
            return
        }
        focus()
        if activeView.selectedItems.isEmpty {
            activeView.select([first.url])
        }
    }

    /// 막대를 내리거나 올린다. 쌓인 뷰가 숨긴 막대의 자리를 접으므로, 레이아웃을 애니메이션하면 미끄러지듯 보인다.
    private func setSearchBarVisible(_ visible: Bool, animated: Bool) {
        guard search.bar.isHidden == visible else { return }
        toolbar.setSearchActive(visible)
        defer { updateNavigationButtons() }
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
