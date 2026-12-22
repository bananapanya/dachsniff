import AppKit
import DachsniffCore

// MARK: - 메뉴/버튼 액션
//
// 메인 메뉴에서 오는 액션은 응답자 체인을 따라 오거나, 포커스가 사이드바에 있으면
// 창이 활성 칸의 컨트롤러로 넘겨 준다(`BrowserWindow.supplementalTarget`).

extension BrowserViewController {
    /// 폴더 하나면 들어가고 여러 항목의 폴더는 각각 새 탭으로 연다.
    func open(_ items: [FileItem]) {
        if items.count == 1, let folder = items.first, folder.isBrowsable {
            navigate(to: folder.url)
            return
        }
        if items.count > 1, onOpenInNewTab != nil { return openInNewTabs(items) }
        for item in items where !item.isBrowsable {
            launcher.open(item.url)
        }
    }

    /// 폴더는 각각 새 탭에서, 파일은 기본 앱으로 연다. 새 탭을 열 수 없으면 일반 열기와 같다.
    func openInNewTabs(_ items: [FileItem]) {
        guard let onOpenInNewTab else {
            open(items)
            return
        }
        for item in items {
            if item.isBrowsable {
                onOpenInNewTab(item.url)
            } else {
                launcher.open(item.url)
            }
        }
    }

    var canInvertSelection: Bool {
        guard !isEditingText, !interactions.isRenaming else { return false }
        if let view = activeView as? ColumnViewController {
            let index = view.selectionColumnIndex
            return view.columns.indices.contains(index) && !view.columns[index].items.isEmpty
        }
        return activeView.itemCount > 0
    }

    @objc func invertSelection(_ sender: Any?) {
        guard canInvertSelection else { return }
        activeView.invertSelection()
    }

    // MARK: - 탐색

    /// 필터나 검색 막대가 떠 있으면 "뒤로"가 그것부터 닫는다.
    var canGoBack: Bool { history.canGoBack || isSearchBarVisible || folderFilter != nil }

    /// 검색 막대가 떠 있으면 검색을 닫고 폴더로 돌아간다(Finder에서 검색이 이력 한 칸인 것과 같다).
    @objc func goBack(_ sender: Any?) {
        if folderFilter != nil {
            closeFolderFilter()
            focus()
            return
        }
        if isSearchBarVisible {
            closeSearch()
            return
        }
        followHistory(.back)
    }

    func bindHistoryMenus() {
        toolbar.backButton.toolTip = "뒤로 · 오른쪽 클릭으로 방문 기록 표시"
        toolbar.forwardButton.toolTip = "앞으로 · 오른쪽 클릭으로 방문 기록 표시"
        toolbar.backButton.contextMenuProvider = { [weak self] in self?.historyMenu(.back) }
        toolbar.forwardButton.contextMenuProvider = { [weak self] in self?.historyMenu(.forward) }
    }

    func historyMenu(_ direction: NavigationHistory.Direction) -> NSMenu? {
        let destinations = history.destinations(direction)
        guard !destinations.isEmpty else { return nil }
        let menu = NSMenu()
        for (index, url) in destinations.enumerated() {
            let item = NSMenuItem(title: url.path, action: nil, keyEquivalent: "")
            MenuItemClosureTarget.attach(to: item) { [weak self] in
                guard let self, self.history.destinations(direction).dropFirst(index).first == url else { return }
                self.followHistory(direction, steps: index + 1)
                self.focus()
            }
            menu.addItem(item)
        }
        return menu
    }

    @objc func goForward(_ sender: Any?) {
        followHistory(.forward)
    }

    @objc func goUp(_ sender: Any?) {
        let from = history.current
        guard hasParent(from) else { return }
        visitDirectory(from.deletingLastPathComponent().standardizedFileURL)
        showCurrentDirectory(selecting: from)
    }

    @objc func goHome(_ sender: Any?) {
        navigate(to: FileManager.default.homeDirectoryForCurrentUser)
    }

    @objc func editPath(_ sender: Any?) {
        pathBar.beginEditing()
    }

    /// ⌘R. 컬럼 보기는 모든 컬럼을 다시 읽는다.
    @objc func reloadDirectory(_ sender: Any?) {
        interactions.decorations.invalidateAll()
        let shown = (activeView as? ColumnViewController)?.columns.flatMap(\.items) ?? activeView.items
        MetadataLookup.icons.refresh(shown.lazy.map(\.url.path))
        if let columns = columnView, !isShowingSearchResults {
            columns.reload()
            return
        }
        reload()
    }

    /// 설정은 모든 탭이 같이 쓰므로 알림으로 모든 탭이 다시 읽는다.
    @objc func toggleHiddenFiles(_ sender: Any?) {
        settings.showHiddenFiles = !settings.showHiddenFiles
    }

    @objc func openSelection(_ sender: Any?) {
        open(activeView.actionItems)
    }

    @objc func openSelectionInNewTab(_ sender: Any?) {
        openInNewTabs(activeView.actionItems)
    }

    @objc func openSelectionInSplit(_ sender: Any?) {
        guard let folder = singleActionFolder else { return }
        onOpenInSplit?(folder)
    }

    @objc func togglePreview(_ sender: Any?) {
        activeView.togglePreview()
    }

    @objc func addToFavorites(_ sender: Any?) {
        onAddToFavorites?(favoriteCandidate)
    }

    @objc func openTerminalHere(_ sender: Any?) {
        openTerminal(at: history.current)
    }

    /// 폴더 하나를 대상으로 했으면 그 폴더에서, 아니면 현재 폴더에서 연다.
    @objc func openTerminalForSelection(_ sender: Any?) {
        openTerminal(at: singleActionFolder ?? history.current)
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

    // MARK: - 문맥 메뉴

    /// 모든 보기 방식이 같이 쓰는 문맥 메뉴. 열릴 때마다 대상에 맞춰 다시 채운다(`FileContextMenu`).
    func makeContextMenu() -> NSMenu {
        contextMenuController.menu
    }

    // MARK: - 대상

    /// 액션 대상 URL. 선택이 없으면 현재 폴더.
    private var actionURLs: [URL] {
        let urls = activeView.actionItems.map(\.url)
        return urls.isEmpty ? [history.current] : urls
    }

    /// 대상이 폴더 하나일 때 그 폴더.
    private var singleActionFolder: URL? {
        guard let item = singleActionItem, item.isBrowsable else { return nil }
        return item.url
    }

    /// 즐겨찾기에 넣을 폴더: 대상이 폴더 하나면 그 폴더, 아니면 현재 폴더(Finder의 "사이드바에 추가"와 같다).
    private var favoriteCandidate: URL {
        singleActionFolder ?? history.current
    }

    private func openTerminal(at directory: URL) {
        let bundleID = settings.terminalBundleID
        if !launcher.openTerminal(at: directory, bundleID: bundleID) {
            statusLabel.stringValue = "터미널 앱을 찾을 수 없습니다: \(bundleID)"
        }
    }
}

// MARK: - NSMenuItemValidation

extension BrowserViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let action = menuItem.action else { return true }
        guard view.window?.acceptsMenuCommand(menuItem) != false else { return false }

        switch action {
        case #selector(goBack(_:)):
            return canGoBack
        case #selector(invertSelection(_:)):
            return canInvertSelection
        case #selector(filterCurrentFolder(_:)):
            return !isEditingText && !interactions.isRenaming && !isShowingSearchResults
        case #selector(findInPane(_:)):
            return true
        case #selector(revealInEnclosingFolder(_:)):
            if menuItem.menu === activeView.contextMenu { menuItem.isHidden = !isShowingSearchResults }
            return isShowingSearchResults && activeView.actionItemCount > 0
        case #selector(goForward(_:)):
            return history.canGoForward
        // 이름이나 경로를 입력하는 동안 ⌘↑·⌘↓는 글자 사이를 옮기는 키다.
        case #selector(goUp(_:)):
            return hasParent(history.current) && !isEditingName
        case #selector(openSelection(_:)), #selector(togglePreview(_:)):
            return activeView.actionItemCount > 0 && !isEditingName
        case #selector(openSelectionInNewTab(_:)):
            let items = activeView.actionItems
            return onOpenInNewTab != nil && items.contains(where: \.isBrowsable)
        case #selector(openSelectionInSplit(_:)):
            return onOpenInSplit != nil && singleActionFolder != nil
        case #selector(addToFavorites(_:)):
            return onAddToFavorites != nil && (canAddToFavorites?(favoriteCandidate) ?? true)
        case #selector(toggleHiddenFiles(_:)):
            menuItem.state = settings.showHiddenFiles ? .on : .off
            return true
        default:
            return validateViewCommand(menuItem) ?? validateFileCommand(menuItem) ?? validateSystemCommand(menuItem) ?? true
        }
    }

    private var isEditingName: Bool {
        interactions.isRenaming || pathBar.isEditingPath
    }

    func hasParent(_ url: URL) -> Bool {
        url.pathComponents.count > 1
    }
}
