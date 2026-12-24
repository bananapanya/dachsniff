import AppKit
import DachsniffCore

// MARK: - 보기 방식과 폴더별 보기 기억
//
// - 다른 폴더로 이동하면 그 폴더에 기억한 설정(없으면 전역 기본)을 적용한다. 보기 방식이 다르면 화면을 바꾼다.
// - 사용자가 바꾼 설정(보기 메뉴, 보기 옵션, 단추, 목록 헤더, 아이콘 확대)은 `settingsFolder`에 기억한다.
//   컬럼 보기 안에서 컬럼을 따라 들어가도 `settingsFolder`는 그대로라 보기 방식이 바뀌지 않는다(Finder와 같다).
// - 보기 방식을 바꾸면 새 화면을 만들고 옛 화면은 버린다. 선택은 현재 폴더 바로 아래 항목만 옮긴다
//   (`ViewModeSwitch.retainedSelection`). 컬럼 보기는 검색 결과를 보여 주는 동안 목록으로 보인다.

extension BrowserViewController {
    /// 이동한 폴더의 설정을 적용한다. 화면을 바꿔도 항목은 채우지 않는다(이어서 `reload`가 읽는다).
    func loadViewSettings(for url: URL) {
        settingsFolder = url
        folderSettings.noteVisited(url)
        applyViewSettings(folderSettings.settings(for: url), populate: false)
    }

    /// 사용자가 설정을 바꿨을 때. 이 폴더에 기억하고 적용한다.
    func changeViewSettings(_ change: (inout ViewSettings) -> Void) {
        var updated = viewSettings
        change(&updated)
        guard updated != viewSettings else { return }
        if updated.mode != viewSettings.mode {
            settingsFolder = currentURL
        }
        // 먼저 적용해 두면 기억이 보내는 알림(다른 탭용)이 이 탭에서는 아무것도 하지 않는다.
        applyViewSettings(updated, populate: true)
        folderSettings.set(updated, for: settingsFolder)
    }

    /// 다른 탭이 기억을 바꿨거나(같은 폴더), 기본값·초기화로 바뀌었을 때 다시 맞춘다.
    func storedViewSettingsDidChange() {
        let stored = folderSettings.settings(for: settingsFolder)
        guard stored != viewSettings else { return }
        applyViewSettings(stored, populate: true)
    }

    /// 설정을 화면에 반영한다. `populate`면 보기 방식을 바꿀 때 새 화면을 지금 항목과 선택으로 채운다.
    func applyViewSettings(_ settings: ViewSettings, populate: Bool) {
        if settings.mode != viewSettings.mode || columnView != nil { closeFolderFilter() }
        viewSettings = settings
        toolbar.showMode(settings.mode)
        toolbar.setPreviewActive(settings.showsPreview)
        syncContentMode(populate: populate)
        content.setPreviewVisible(settings.showsPreview && content.mode != .column)
        updatePreviewPane()
        ViewOptionsCoordinator.shared.settingsDidChange(in: self)
    }

    /// 실제로 띄울 화면을 설정·검색 상태에 맞춘다. 이미 맞으면 설정만 적용한다.
    func syncContentMode(populate: Bool) {
        let mode = ViewModeSwitch.effectiveMode(viewSettings.mode, isShowingSearchResults: isShowingSearchResults)
        guard mode != content.mode else {
            activeView.apply(viewSettings)
            adoptDisplayedOrder()
            return
        }
        let old = activeView
        (old as? FileListViewController)?.cancelSizeRequest()
        let hadFocus = isFocusInContent
        let selection = old.selectedItems.map(\.url)
        let carried: [FileItem]? = old is ColumnNavigatingView ? nil : ((old as? FileListViewController)?.sourceItems ?? old.items)
        if interactions.isRenaming { interactions.renameController.cancel() }

        let view = content.install(mode, settings: viewSettings)
        bindContentView(view)
        if hadFocus { focus() }
        // 떠 있는 Quick Look 패널은 스스로 새 화면을 찾지 않아, 사라진 화면의 항목을 계속 보여 준다.
        PreviewService.updatePanelController()
        guard populate else { return }
        fill(view, carried: carried, selection: selection)
    }

    /// 정렬을 바꾸면 화면이 항목을 새 순서로 들고 있다. 실시간 갱신이 고칠 목록도 그 순서로 맞춘다.
    /// 옛 순서로 남겨 두면 파일 하나가 바뀔 때마다 폴더 전체를 다시 정렬한다.
    private func adoptDisplayedOrder() {
        guard !isShowingSearchResults, let shown = shownFolder else { return }
        let items: [FileItem]
        switch activeView {
        case let list as FileListViewController where list.deferredShow == nil: items = list.sourceItems
        case let collection as FileCollectionController where collection.deferredShow == nil: items = collection.allItems
        default: return
        }
        if items.count == shown.items.count { shownFolder = (shown.url, items) }
    }

    private func fill(_ view: PaneContentView, carried: [FileItem]?, selection: [URL]) {
        if isShowingSearchResults {
            view.showsItemLocations = true
            view.show(search.results.items, keepingState: false)
            view.select(selection)
            updateStatus()
            return
        }
        let retained = ViewModeSwitch.retainedSelection(selection, in: currentURL)
        pendingSelection = retained.isEmpty ? nil : (retained, false, selectionGuard())
        if view is ColumnNavigatingView {
            reloadColumns()
        } else if let carried, shownFolder?.url.path == currentURL.path {
            shownFolder = (currentURL, carried)
            interactions.folderURL = currentURL
            view.show(carried, keepingState: false)
            noteAutomaticSelection()
            applyPendingSelection()
            updateStatus()
            updateWatchedFolders()
        } else {
            shownFolder = nil
            loadFolder()
        }
    }

    /// 새 화면에 칸의 콜백을 단다(보기 방식을 바꿀 때마다).
    func bindContentView(_ view: PaneContentView) {
        if let list = view as? FileListViewController {
            list.folderSizeTable = { [weak self] in self?.visibleSizeTable() }
            list.onTreeChange = { [weak self] in
                self?.updateWatchedFolders()
                self?.restorePositionIfReady()
                self?.applyPendingSelection()
                self?.updateStatus()
            }
            list.onMeasuredSize = { [weak self] item, bytes in
                guard let self, let shown = self.shownFolder, shown.url == self.currentURL,
                      let offset = shown.items.firstIndex(of: item) else { return }
                var updated = shown.items
                updated[offset] = item.with(size: bytes)
                self.apply(.success(updated), for: shown.url)
            }
            list.onSizeFailure = { [weak self] in self?.statusLabel.stringValue = $0 }
            list.onTreeError = { [weak self] in self?.statusLabel.stringValue = $0.localizedDescription }
        }
        view.onOpen = { [weak self] items in self?.open(items) }
        view.onOpenInNewTab = { [weak self] items in self?.openInNewTabs(items) }
        view.onBack = { [weak self] in self?.goBack(nil) }
        view.onSelectionChange = { [weak self] in self?.selectionDidChange() }
        view.onCancel = { [weak self] in self?.cancelFromContent() ?? false }
        view.onViewSettingsChange = { [weak self] settings in
            self?.changeViewSettings { $0 = settings }
        }
        view.contextMenu = makeContextMenu()
        guard let columns = view as? ColumnNavigatingView else { return }
        columns.showsHiddenFiles = settings.showHiddenFiles
        columns.onBeforeColumnChange = { [weak self] in self?.rememberPosition() }
        columns.onColumnPathChange = { [weak self] url in self?.columnPathDidChange(url) }
        columns.onColumnLoad = { [weak self] _ in self?.columnDidLoad() }
    }

    private func selectionDidChange() {
        updateStatus()
        updatePreviewPane()
    }

    /// 미리보기 패널이 지금 선택(없으면 지금 폴더)을 따라가게 한다.
    func updatePreviewPane() {
        content.previewSelection(in: currentURL)
    }

    var isFocusInContent: Bool { content.view.containsFirstResponder }

    // MARK: - 컬럼 보기

    /// 컬럼 보기에서 이 폴더로 가는 것이 컬럼 안에서의 이동인지(보이는 컬럼의 폴더이거나 가장 깊은 컬럼의 하위 폴더).
    func isWithinColumns(_ url: URL) -> Bool {
        guard let columns = columnView, !isShowingSearchResults else { return false }
        let directories = columns.columnDirectories
        return directories.contains { ColumnChain.isSame($0, url) }
            || directories.last.map { ColumnChain.isSame($0, url.deletingLastPathComponent()) } == true
    }

    /// 컬럼을 현재 폴더에 맞춘다. 이미 그 폴더까지 보이면 그 컬럼만 다시 읽는다(선택 유지).
    func reloadColumns() {
        guard let columns = columnView else { return }
        discardFolderListing()
        let url = currentURL
        if columns.columnDirectories.last.map({ ColumnChain.isSame($0, url) }) == true {
            columns.reloadColumn(url)
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            columns.showPath(url, root: ViewModeSwitch.columnRoot(for: url, home: home))
            noteAutomaticSelection()
        }
        restorePositionIfReady()
        applyPendingSelection()
        updateStatus()
        updateWatchedFolders()
    }

    /// 사용자가 컬럼을 따라 들어가거나 나왔을 때: 이력과 경로 바만 맞춘다(화면은 이미 그 폴더를 보여 준다).
    private func columnPathDidChange(_ url: URL) {
        defer { updatePreviewPane() }
        endSearchForNavigation()
        pendingSelection = nil
        pendingPosition = nil
        BrowserLibrary.shared.remember(url, as: .folders)
        history.visit(url.standardizedFileURL)
        pathBar.show(url)
        statusBar.loadVolume(for: url)
        updateNavigationButtons()
        onNavigate?(url)
        updateStatus()
        updateWatchedFolders()
    }

    private func columnDidLoad() {
        BrowserLibrary.shared.remember(currentURL, as: .folders)
        restorePositionIfReady()
        applyPendingSelection()
        updateStatus()
        updatePreviewPane()
        updateWatchedFolders()
    }

    /// 숨김 파일 설정이 바뀌었을 때(모든 탭).
    func hiddenFilesSettingDidChange() {
        if let columns = columnView, !isShowingSearchResults {
            columns.showsHiddenFiles = settings.showHiddenFiles
            return
        }
        reload()
    }
}
