import AppKit
import DachsniffCore

// MARK: - 파일 작업 명령 (파일·편집 메뉴, 문맥 메뉴)
//
// 대상은 다른 명령과 같다: 선택되지 않은 항목을 우클릭했으면 그 항목, 아니면 선택 항목(`activeView.actionItems`).
// 붙여넣기·새 폴더는 이 화면의 폴더에 한다. 검색 결과를 보는 동안에는 "이 폴더"가 없으므로 꺼진다.
//
// 오려두기·복사하기·붙여넣기·실행 취소는 표준 선택자(`cut:` 등)라 응답자 체인을 따른다.
// 경로 입력란이나 이름 입력란을 편집하는 중에는 그 입력란이 먼저 받으므로 글자 편집이 그대로 된다.

extension BrowserViewController {
    // MARK: - 파일 메뉴

    @objc func newFolderInCurrentDirectory(_ sender: Any?) {
        guard !isShowingSearchResults else { return NSSound.beep() }
        perform(.newFolder(in: currentURL, name: nil), renameResult: true)
    }

    @objc func renameSelectedItem(_ sender: Any?) {
        if activeView.actionItems.count > 1 { return batchRename(activeView.actionItems) }
        guard let item = singleActionItem else { return }
        activeView.beginRenaming(item.url)
    }

    @objc func duplicateSelectedItems(_ sender: Any?) {
        perform(.duplicate(actionItemURLs))
    }

    @objc func makeAliasOfSelectedItems(_ sender: Any?) {
        perform(.makeAlias(actionItemURLs, in: nil))
    }

    @objc func compressSelectedItems(_ sender: Any?) {
        perform(.compress(actionItemURLs))
    }

    @objc func moveSelectedItemsToTrash(_ sender: Any?) {
        perform(.moveToTrash(actionItemURLs))
    }

    // MARK: - 편집 메뉴

    @objc func cut(_ sender: Any?) {
        fileOperations?.pasteboard.cut(actionItemURLs)
    }

    @objc func copy(_ sender: Any?) {
        fileOperations?.pasteboard.copy(actionItemURLs)
    }

    @objc func paste(_ sender: Any?) {
        paste(forceMove: false)
    }

    /// ⌥⌘V: 클립보드의 항목을 이 폴더로 옮긴다(Finder의 "항목을 여기로 이동").
    @objc func moveCopiedItemsHere(_ sender: Any?) {
        paste(forceMove: true)
    }

    @objc func undo(_ sender: Any?) {
        fileOperations?.undo(window: view.window) { [weak self] result in
            self?.selectResults(result.resultURLs, rename: false)
        }
    }

    @objc func redo(_ sender: Any?) {
        fileOperations?.redo(window: view.window) { [weak self] result in
            self?.selectResults(result.resultURLs, rename: false)
        }
    }

    private func paste(forceMove: Bool) {
        guard !isShowingSearchResults, let pasteboard = fileOperations?.pasteboard,
              let transfer = pasteboard.pendingTransfer(forceMove: forceMove) else {
            NSSound.beep()
            return
        }
        let cut = pasteboard.beginPaste(transfer)
        fileOperations?.perform(transfer.pasteOperation(into: currentURL), window: view.window, cut: cut) { [weak self] result in
            self?.selectResults(result.resultURLs, rename: false)
        }
    }

    // MARK: - 메뉴 검사

    /// 파일 작업 메뉴면 켤지 여부, 아니면 nil. 글자를 편집하는 중에는 끈다(⌘⌫·F2가 입력란에 가도록).
    func validateFileCommand(_ menuItem: NSMenuItem) -> Bool? {
        guard let action = menuItem.action else { return nil }
        let available = fileOperations != nil && !isEditingText && !interactions.isRenaming
        let hasFolder = available && !isShowingSearchResults
        switch action {
        case #selector(showPackageContents(_:)):
            return singleActionItem?.isPackage == true && singleActionItem?.isDirectory == true
        case #selector(revealOriginal(_:)):
            return singleActionItem?.isLink == true
        case #selector(groupSelection(_:)):
            return available && groupingParent != nil
        case #selector(extractHere(_:)), #selector(extractTo(_:)), #selector(extractInFolder(_:)):
            return available && canExtract
        case #selector(registerTemplate(_:)):
            guard let item = singleActionItem, !item.isDirectory, !item.isLink else { return false }
            return available && !BrowserLibrary.shared.templates.contains { $0.path == item.url.path }
        case #selector(createTextFile(_:)), #selector(createMarkdownFile(_:)),
             #selector(createFromTemplate(_:)), #selector(newFolderInCurrentDirectory(_:)):
            return hasFolder
        case #selector(renameSelectedItem(_:)):
            menuItem.title = actionItemURLs.count > 1 ? "일괄 이름 변경…" : "이름 변경"
            return available && !actionItemURLs.isEmpty
        case #selector(compressSelectedItems(_:)):
            menuItem.title = compressTitle
            return available && !actionItemURLs.isEmpty
        case #selector(duplicateSelectedItems(_:)), #selector(makeAliasOfSelectedItems(_:)),
             #selector(moveSelectedItemsToTrash(_:)), #selector(cut(_:)), #selector(copy(_:)):
            return available && !actionItemURLs.isEmpty
        case #selector(paste(_:)):
            return hasFolder && fileOperations?.pasteboard.pendingTransfer(forceMove: false) != nil
        case #selector(moveCopiedItemsHere(_:)):
            return hasFolder && fileOperations?.pasteboard.pendingTransfer(forceMove: true) != nil
        case #selector(undo(_:)):
            menuItem.title = fileOperations?.undoMenuTitle ?? "실행 취소"
            return fileOperations?.canUndo ?? false
        case #selector(redo(_:)):
            menuItem.title = fileOperations?.redoMenuTitle ?? "실행 복귀"
            return fileOperations?.canRedo ?? false
        default:
            return nil
        }
    }

    // MARK: - 대상

    private var actionItemURLs: [URL] {
        activeView.actionItems.map(\.url)
    }

    private var singleActionItem: FileItem? {
        let items = activeView.actionItems
        return items.count == 1 ? items[0] : nil
    }

    /// Finder처럼 대상을 제목에 넣는다: "“a.txt” 압축", "3개 항목 압축".
    private var compressTitle: String {
        let items = activeView.actionItems
        switch items.count {
        case 0: return "압축"
        case 1: return "“\(items[0].name)” 압축"
        default: return "\(items.count)개 항목 압축"
        }
    }
}
