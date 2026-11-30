import AppKit
import FinderPlusCore

// MARK: - 메뉴/버튼 액션
//
// 메인 메뉴에서 오는 액션은 응답자 체인을 따라 오거나, 포커스가 사이드바에 있으면
// 창이 활성 칸의 컨트롤러로 넘겨 준다(`BrowserWindow.supplementalTarget`).

extension BrowserViewController {
    /// 폴더 하나면 들어가고(검색 중이면 검색이 끝난다), 그 외에는 파일을 기본 앱으로 연다.
    func open(_ items: [FileItem]) {
        if items.count == 1, let folder = items.first, folder.isBrowsable {
            navigate(to: folder.url)
            return
        }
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

    // MARK: - 탐색

    /// 검색 막대가 떠 있으면 검색을 닫고 폴더로 돌아간다(Finder에서 검색이 이력 한 칸인 것과 같다).
    @objc func goBack(_ sender: Any?) {
        if isSearchBarVisible {
            closeSearch()
            return
        }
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

    /// ⌘R. 컬럼 보기는 모든 컬럼을 다시 읽는다.
    @objc func reloadDirectory(_ sender: Any?) {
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

    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(makeContextItem("열기", #selector(openSelection(_:))))
        menu.addItem(makeContextItem("새 탭에서 열기", #selector(openSelectionInNewTab(_:))))
        menu.addItem(makeContextItem("오른쪽 분할에서 열기", #selector(openSelectionInSplit(_:))))
        menu.addItem(makeContextItem("터미널에서 열기", #selector(openTerminalForSelection(_:))))
        // 검색 결과에서만 보인다(검사에서 숨긴다).
        menu.addItem(makeContextItem("상위 폴더에서 보기", #selector(revealInEnclosingFolder(_:))))
        menu.addItem(.separator())
        fileCommandContextItems(make: makeContextItem).forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(makeContextItem("즐겨찾기에 추가", #selector(addToFavorites(_:))))
        menu.addItem(makeContextItem("Finder에서 보기", #selector(revealInFinder(_:))))
        menu.addItem(makeContextItem("경로 복사", #selector(copyPath(_:))))
        return menu
    }

    private func makeContextItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - 대상

    /// 액션 대상 URL. 선택이 없으면 현재 폴더.
    private var actionURLs: [URL] {
        let urls = activeView.actionItems.map(\.url)
        return urls.isEmpty ? [history.current] : urls
    }

    /// 대상이 폴더 하나일 때 그 폴더.
    private var singleActionFolder: URL? {
        let items = activeView.actionItems
        return items.count == 1 && items[0].isBrowsable ? items[0].url : nil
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

        switch action {
        case #selector(goBack(_:)):
            return history.canGoBack || isSearchBarVisible
        case #selector(findInPane(_:)):
            return true
        case #selector(revealInEnclosingFolder(_:)):
            if menuItem.menu === activeView.contextMenu { menuItem.isHidden = !isShowingSearchResults }
            return isShowingSearchResults && !activeView.actionItems.isEmpty
        case #selector(goForward(_:)):
            return history.canGoForward
        case #selector(goUp(_:)):
            return hasParent(history.current)
        case #selector(openSelection(_:)), #selector(togglePreview(_:)):
            return !activeView.actionItems.isEmpty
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
            return validateViewCommand(menuItem) ?? validateFileCommand(menuItem) ?? true
        }
    }
}
