import AppKit
import DachsniffCore

extension BrowserViewController {
    @objc func filterCurrentFolder(_ sender: Any?) {
        guard !isShowingSearchResults, !interactions.isRenaming else { return }
        if let folderFilter { return folderFilter.focus() }
        if isSearchBarVisible { closeSearch() }
        let column = (activeView as? ColumnViewController)?.columns.last
        guard let host = (activeView as? FolderFilterHost) ?? column else { return }
        rememberPosition()
        let bar = FolderFilterBar(host: host)
        folderFilter = bar
        updateNavigationButtons()
        bar.initialSelection = (column?.selectedItems ?? activeView.selectedItems).map(\.url)
        bar.onClose = { [weak self] in
            self?.closeFolderFilter()
            self?.focus()
        }
        bar.onUpdate = { [weak self] in
            guard let self else { return }
            self.applyPendingSelection()
            self.updateStatus()
            self.updatePreviewPane()
            (self.activeView as? ColumnViewController)?.refreshFollowers()
        }
        bar.onEnter = { [weak self] in
            guard let self, let first = self.activeView.items.first else { return }
            if self.activeView.selectedItems.isEmpty { self.activeView.select([first.url]) }
            self.focus()
        }
        header.addArrangedSubview(bar)
        bar.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        bar.focus()
    }

    func closeFolderFilter(restoreSelection: Bool = true) {
        guard let bar = folderFilter else { return }
        let hadFocus = bar.containsFirstResponder
        folderFilter = nil
        updateNavigationButtons()
        let restore = restoreSelection && activeView.selectedItems.isEmpty && !bar.initialSelection.isEmpty
        bar.stop()
        if restore { activeView.select(bar.initialSelection) }
        if hadFocus { focus() }
        updateStatus()
    }
}

extension FileListViewController: FolderFilterHost {
    var filterSource: [FileItem] { sourceItems }
    var orderedSource: [FileItem]? {
        viewSettings.grouping == .none && expandedContents.isEmpty ? rows.items : nil
    }

    func redrawFilter() {
        let next = makeRows(sourceItems)
        pruneTree(using: next)
        reloadKeepingState(next)
        previewService.refresh()
    }
}

extension FileCollectionController: FolderFilterHost {
    var filterSource: [FileItem] { allItems }
    var orderedSource: [FileItem]? {
        sections.count == 1 && sections[0].title.isEmpty ? sections[0].items : nil
    }
    func redrawFilter() { reloadKeepingState() }
}
