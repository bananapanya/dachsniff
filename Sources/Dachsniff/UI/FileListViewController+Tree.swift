import AppKit
import DachsniffCore

extension FileListViewController {
    var expandedFolders: [URL] { Array(expandedContents.keys) }

    func canExpand(_ item: FileItem) -> Bool {
        filterBar?.matches == nil && !showsItemLocations && item.isBrowsable && !item.isLink
    }

    func handleTreeKey(right: Bool) -> Bool {
        guard filterBar?.matches == nil, !showsItemLocations, !interactions.isRenaming,
              selectedItems.count == 1, let item = selectedItems.first else { return false }
        if right {
            guard canExpand(item) else { return false }
            if expandedContents[item.url] == nil {
                toggleTree(item)
            } else if let index = row(of: item.url), let next = rows.item(at: index + 1),
                      rows.depth(of: next.url) > rows.depth(of: item.url) {
                select([next.url])
            }
            return true
        }
        if expandedContents[item.url] != nil {
            toggleTree(item)
            return true
        }
        guard rows.depth(of: item.url) > 0 else { return false }
        return select([item.url.deletingLastPathComponent()])
    }

    func toggleTree(_ item: FileItem) {
        guard canExpand(item), !interactions.isRenaming, row(of: item.url) != nil else { return }
        if expandedContents.removeValue(forKey: item.url) != nil {
            childRequests[item.url] = nil
            redrawTree()
        } else {
            expandedContents[item.url] = []
            redrawTree()
            reloadChild(item.url)
        }
    }

    /// 같은 폴더에서 여러 번 갱신되거나 접었다가 다시 펼쳐도 마지막 요청만 반영한다.
    @discardableResult
    func reloadChild(_ folder: URL) -> Bool {
        guard !showsItemLocations, let url = expandedContents.keys.first(where: { ItemListDiff.key(for: $0) == ItemListDiff.key(for: folder) }) else { return false }
        let request = UUID()
        childRequests[url] = request
        let sizes = folderSizeTable?()
        let hidden = BrowserSettings().showHiddenFiles
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let loaded = Result { try DirectoryLoader().load(url, includeHidden: hidden) }
                .map { BrowserViewController.fillingFolderSizes($0, in: url, from: sizes, waiting: false) }
            DispatchQueue.main.async {
                guard let self, self.childRequests[url] == request else { return }
                self.childRequests[url] = nil
                switch loaded {
                case .success(let filled):
                    self.expandedContents[url] = filled.items
                    self.redrawTree()
                    if !filled.isComplete || sizes !== self.folderSizeTable?() {
                        self.refreshExpandedSizes()
                    }
                case .failure(let error):
                    self.expandedContents[url] = nil
                    self.redrawTree()
                    self.onTreeError?(error)
                }
            }
        }
        return true
    }

    /// 펼친 폴더는 색인에서 크기만 가져온다. 바뀐 폴더가 여럿이어도 한 번만 다시 그린다.
    func refreshExpandedSizes() {
        guard !expandedContents.isEmpty, let table = folderSizeTable?() else { return }
        let snapshot = expandedContents
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var updates: [URL: [FileItem]] = [:]
            for (url, items) in snapshot where items.contains(where: { $0.isDirectory }) {
                let filled = table.filling(items, inFolderAt: SearchIndexService.canonicalPath(url))
                if filled != items { updates[url] = filled }
            }
            guard !updates.isEmpty else { return }
            let changes = updates
            DispatchQueue.main.async {
                guard let self, self.folderSizeTable?() === table else { return }
                var changed = false
                for (url, items) in changes where self.expandedContents[url] == snapshot[url] {
                    self.expandedContents[url] = items
                    changed = true
                }
                if changed { self.redrawTree() }
            }
        }
    }

    func pruneTree(using visible: SectionedRows) {
        guard filterBar?.matches == nil else { return }
        for url in expandedFolders {
            if let row = visible.row(of: url), let item = visible.item(at: row), canExpand(item) { continue }
            expandedContents[url] = nil
            childRequests[url] = nil
        }
    }

    func redrawTree() {
        deferredTreeRefresh = interactions.isRenaming
        guard !deferredTreeRefresh else { return }
        guard filterBar?.matches == nil else { return }
        let updated = makeRows(sourceItems)
        pruneTree(using: updated)
        reloadKeepingState(updated)
        previewService.refresh()
        onTreeChange?()
    }
}
