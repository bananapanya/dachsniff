import AppKit
import DachsniffCore

extension FileListViewController {
    var expandedFolders: [URL] { Array(expandedContents.keys) }

    /// 먼저 상위 경로가 남도록 한다. 저장량은 탭의 짧은 이력에 한정한다.
    var expansionForHistory: [URL] {
        expandedFolders.sorted { rows.depth(of: $0) < rows.depth(of: $1) }
    }

    /// 복귀 시 현재 목록에서 확인된 폴더만 연다. 사라졌거나 링크로 바뀐 경로는 읽지 않는다.
    /// 펼친 내용이 도착하면 onTreeChange가 다음 단계의 복원을 이어 간다.
    func restoreTreeIfReady(_ folders: [URL]) -> Bool {
        guard !folders.isEmpty else { return true }
        for folder in folders where !restorationAttempts.contains(folder) {
            guard let row = row(of: folder), let item = item(at: row), canExpand(item) else { continue }
            if childRequests.count >= 3 { return false }
            restorationAttempts.insert(folder)
            if expandedContents[item.url] == nil {
                expandedContents[item.url] = []
                reloadChild(item.url)
            }
        }
        guard childRequests.isEmpty else { return false }
        restorationAttempts.removeAll()
        return true
    }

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
            childRequests.removeValue(forKey: item.url)?.cancel()
            changedWhileLoading.remove(item.url)
            expandedSizePaths[item.url] = nil
            redrawTree()
        } else {
            expandedContents[item.url] = []
            redrawTree()
            reloadChild(item.url)
        }
    }

    /// 펼친 폴더를 다시 읽는다. 접었다가 다시 펼쳐도 마지막 요청만 반영한다.
    /// 읽는 중이면 끝난 뒤 한 번 더 읽는다. `restarting`이면 끊고 처음부터 읽는다(⌘R, 숨김 파일 설정).
    func reloadChild(_ folder: URL, restarting: Bool = false) {
        let key = ItemListDiff.key(for: folder)
        guard !showsItemLocations, let url = expandedContents.keys.first(where: { ItemListDiff.key(for: $0) == key }) else { return }
        if childRequests[url] != nil, !restarting {
            changedWhileLoading.insert(url)
            return
        }
        changedWhileLoading.remove(url)
        let sort = (key: viewSettings.sortKey, ascending: viewSettings.sortAscending)
        let started = ProcessInfo.processInfo.systemUptime
        let request = SearchCancellation()
        childRequests.updateValue(request, forKey: url)?.cancel()
        let sizes = folderSizeTable?()
        let hidden = BrowserSettings().showHiddenFiles
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var loaded = Result { try DirectoryLoader().load(url, includeHidden: hidden) { request.isCancelled } }
                .map { BrowserViewController.fillingFolderSizes($0, in: url, from: sizes, waiting: false) }
            if case .success(var filled) = loaded {
                filled.items = FileItemSorter.sorted(filled.items, by: sort.key, ascending: sort.ascending)
                loaded = .success(filled)
            }
            guard !request.isCancelled else { return }
            DispatchQueue.main.async {
                guard let self, self.childRequests[url] === request else { return }
                self.childRequests[url] = nil
                if self.changedWhileLoading.remove(url) != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + BrowserViewController.pauseBeforeReload(after: started)) { [weak self] in
                        self?.reloadChild(url)
                    }
                }
                switch loaded {
                case .success(let filled):
                    self.expandedSizePaths[url] = filled.path
                    // 빈 폴더는 처음 펼친 것과 구별되지 않으므로 다시 그린다.
                    let isUnchanged = !filled.items.isEmpty && self.expandedContents[url] == filled.items
                    self.expandedContents[url] = filled.items
                    if isUnchanged, !self.interactions.isRenaming, self.filterBar?.matches == nil {
                        self.refreshCounts.unchanged += 1
                        self.onTreeChange?()
                    } else {
                        self.redrawTree()
                    }
                    if !filled.isComplete || sizes !== self.folderSizeTable?() {
                        self.refreshExpandedSizes()
                    }
                case .failure(let error):
                    self.expandedSizePaths[url] = nil
                    self.expandedContents[url] = nil
                    self.redrawTree()
                    self.onTreeError?(error)
                }
            }
        }
    }

    /// 펼친 폴더는 색인에서 크기만 가져온다. 바뀐 폴더가 여럿이어도 한 번만 다시 그린다.
    func refreshExpandedSizes(changed paths: Set<String>? = nil) {
        guard !expandedContents.isEmpty, let table = folderSizeTable?() else { return }
        let known = expandedSizePaths
        let snapshot = expandedContents.filter { url, _ in
            guard let paths, let path = known[url] else { return true }
            return paths.contains(path)
        }
        guard !snapshot.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var updates: [URL: (path: String, items: [FileItem], changed: [FileItem])] = [:]
            for (url, items) in snapshot where items.contains(where: { $0.isDirectory }) {
                let path = known[url] ?? SearchIndexService.canonicalPath(url)
                let filled = table.filling(items, inFolderAt: path)
                let changed = zip(items, filled).compactMap { $0.size == $1.size ? nil : $1 }
                if !changed.isEmpty || known[url] == nil { updates[url] = (path, filled, changed) }
            }
            guard !updates.isEmpty else { return }
            let changes = updates
            DispatchQueue.main.async {
                guard let self, self.folderSizeTable?() === table else { return }
                var changed: [FileItem] = []
                for (url, update) in changes where self.expandedContents[url] == snapshot[url] {
                    self.expandedSizePaths[url] = update.path
                    guard !update.changed.isEmpty else { continue }
                    self.expandedContents[url] = update.items
                    changed.append(contentsOf: update.changed)
                }
                if !changed.isEmpty, !self.updateSizeCells(changed) { self.redrawTree() }
            }
        }
    }

    func pruneTree(using visible: SectionedRows) {
        guard filterBar?.matches == nil else { return }
        for url in expandedFolders {
            if let row = visible.row(of: url), let item = visible.item(at: row), canExpand(item) { continue }
            expandedSizePaths[url] = nil
            expandedContents[url] = nil
            childRequests.removeValue(forKey: url)?.cancel()
            changedWhileLoading.remove(url)
        }
    }

    func redrawTree() {
        deferredTreeRefresh = interactions.isRenaming
        guard !deferredTreeRefresh else { return }
        guard filterBar?.matches == nil else { return }
        let updated = makeRows(sourceItems, reusing: rows)
        pruneTree(using: updated)
        reloadKeepingState(updated)
        cancelStaleSizeRequest()
        previewService.refresh()
        onTreeChange?()
    }
}
