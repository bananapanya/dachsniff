import Foundation
import DachsniffCore

// MARK: - 폴더 읽기와 실시간 갱신
//
// 폴더 목록은 백그라운드에서 읽고 결과만 메인 스레드에서 화면에 반영한다(`apply`). 컬럼 보기는 컬럼이 스스로 읽는다.
//
// 이 탭이 보고 있는 폴더(컬럼 보기면 보이는 모든 폴더 컬럼)를 `DirectoryWatcher`로 지켜본다.
// 이 앱이든 다른 앱이든 내용이 바뀌면:
// - 바뀐 이름이 몇 개뿐이면 그 항목만 다시 읽어 목록을 고치고(`ItemListPatch`), 아니면 폴더를 다시 읽는다.
// - 화면은 같은 폴더를 다시 받은 것으로 보고(`keepingState`) 바뀐 곳만 다시 그린다. 선택·스크롤·이름 편집이 그대로다.
// - 컬럼 보기는 바뀐 폴더의 컬럼만 다시 읽는다.
// 태그 점·iCloud 상태(장식)는 바뀐 이름만 다시 읽는다(`ItemDecorationController`).
// 검색 결과를 보는 동안은 지켜보지 않는다(결과는 작업 알림으로 고친다). FSEvents가 오지 않는 볼륨을 위해
// 파일 작업 뒤 다시 읽기(`+FileOperations`)는 그대로 둔다.
//
// 폴더 항목의 크기는 퀵서치 색인으로 센 값(`FolderSizeService`)을 읽는 김에 채운다. 그래서 목록의 크기 칸·크기순 정렬·
// 크기로 묶기가 폴더에도 그대로 된다. 색인이 아직 준비되지 않았거나 색인 밖(제외 폴더 등)이면 지금처럼 비어 있다.
// 표가 새로 나오면(색인이 바뀌면) 보이는 목록의 크기만 다시 채운다(`refreshFolderSizes`).
// 폴더를 여는 길은 색인 잠금을 기다리지 않는다: 색인을 고치는 중이면 목록을 크기 없이 먼저 보이고 곧바로 다시 채운다.

extension BrowserViewController {
    /// 검색 결과와 컬럼은 별도 목록을 갖는다. 이전 폴더의 전체 배열과 크기 조회를 붙들지 않는다.
    func discardFolderListing() {
        loadGeneration += 1
        folderLoad?.cancel()
        folderLoad = nil
        isLoadingFolder = false
        reloadsAfterLoad = false
        shownFolder = nil
        folderError = nil
        displayedSizePath = nil
        statusBar.folderBytes = nil
    }

    /// 목록을 백그라운드에서 읽는다. 읽는 동안 위치가 바뀌면 결과를 버린다.
    func loadFolder() {
        let url = history.current
        let includeHidden = settings.showHiddenFiles
        let loader = self.loader
        let sizes = visibleSizeTable()

        loadGeneration += 1
        let generation = loadGeneration
        folderLoad?.cancel()
        let token = SearchCancellation()
        folderLoad = token
        isLoadingFolder = true
        reloadsAfterLoad = false
        let sort = (key: viewSettings.sortKey, ascending: viewSettings.sortAscending)
        let started = ProcessInfo.processInfo.systemUptime

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var loaded = Result { try loader.load(url, includeHidden: includeHidden, isCancelled: { token.isCancelled }) }
                .map { Self.fillingFolderSizes($0, in: url, from: sizes, waiting: false) }
            if case .success(var filled) = loaded {
                // 메인 스레드의 정렬은 이미 정렬된 목록을 확인만 하게 한다.
                filled.items = FileItemSorter.sorted(filled.items, by: sort.key, ascending: sort.ascending)
                loaded = .success(filled)
            }
            guard !token.isCancelled else { return }
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation else { return }
                self.folderLoad = nil
                self.isLoadingFolder = false
                self.displayedSizePath = (try? loaded.get())?.path
                self.statusBar.folderBytes = (try? loaded.get())?.folderBytes
                self.apply(loaded.map(\.items), for: url)
                if self.deferredFolderSizes || (try? loaded.get())?.isComplete == false || sizes !== self.searchIndex?.folderSizes.table {
                    self.refreshFolderSizes()
                }
                if self.reloadsAfterLoad { self.reloadLater(after: started) }
            }
        }
    }

    /// 보고 있는 폴더가 바뀌었을 때. 읽는 중이면 끊지 않고 끝난 뒤 한 번 더 읽는다.
    /// 끊고 다시 시작하면 계속 바뀌는 큰 폴더는 끝내 읽지 못한다.
    func refreshFolder() {
        if isLoadingFolder {
            reloadsAfterLoad = true
        } else {
            loadFolder()
        }
    }

    private func reloadLater(after started: TimeInterval) {
        reloadsAfterLoad = false
        let generation = loadGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pauseBeforeReload(after: started)) { [weak self] in
            // 그 사이 새로 읽기 시작했으면 그것이 더 새것이다.
            guard let self, self.loadGeneration == generation else { return }
            self.loadFolder()
        }
    }

    /// 계속 바뀌는 폴더를 쉬지 않고 읽지 않도록, 앞 읽기에 걸린 만큼(1초까지) 쉰다.
    static func pauseBeforeReload(after started: TimeInterval) -> TimeInterval {
        min(ProcessInfo.processInfo.systemUptime - started, 1)
    }

    /// 화면에서 빠진 탭이면 목록 갱신을 탭이 다시 보일 때까지 미룬다.
    func defersListing() -> Bool {
        guard isViewLoaded, view.superview == nil else { return false }
        deferredListing = true
        return true
    }

    func showDeferredChanges() {
        if deferredListing {
            deferredListing = false
            if let columns = columnView { columns.reload() } else { reload() }
        }
        if deferredFolderSizes { refreshFolderSizes() }
    }

    /// 읽은 폴더 목록을 화면에 반영한다(실시간 갱신이 고친 목록도 여기로 온다).
    func apply(_ result: Result<[FileItem], Error>, for url: URL) {
        // 읽는 사이 검색 결과를 보여 주기 시작했거나 컬럼 보기로 바뀌었으면 버린다.
        guard !isShowingSearchResults, columnView == nil else { return }
        let isSameFolder = shownFolder.map { $0.url.path == url.path } ?? false
        interactions.folderURL = url
        switch result {
        case .success(let items):
            if !isSameFolder { BrowserLibrary.shared.remember(url, as: .folders) }
            shownFolder = (url, items)
            folderError = nil
            activeView.show(items, keepingState: isSameFolder)
            restorePositionIfReady()
            applyPendingSelection()
            updateStatus()
            if !isSameFolder { updatePreviewPane() }
        case .failure(let error):
            pendingPosition = nil
            shownFolder = (url, [])
            folderError = error
            activeView.show([], keepingState: false)
            updateStatus()
        }
        updateWatchedFolders()
    }

    /// 지켜볼 폴더를 지금 화면에 맞춘다(폴더 목록을 반영할 때, 컬럼이 바뀔 때, 검색을 시작·끝낼 때).
    func updateWatchedFolders() {
        if isShowingSearchResults {
            watcher.watch([])
        } else if let columns = columnView {
            watcher.watch(columns.columnDirectories)
        } else {
            watcher.watch([currentURL] + ((activeView as? FileListViewController)?.expandedFolders ?? []))
        }
    }

    func folderDidChange(_ folder: URL, _ change: DirectoryWatcher.Change) {
        guard !isShowingSearchResults else { return }
        // 태그(xattr)만 바뀐 경우도 여기로 온다. 목록은 그대로여도 장식은 다시 읽는다.
        if change.directoryChanged {
            interactions.decorations.invalidateAll(in: folder)
        } else {
            interactions.decorations.invalidate(change.changedNames.map { folder.appendingPathComponent($0, isDirectory: false) })
        }
        guard !defersListing() else { return }
        if let columns = columnView {
            columns.reloadColumn(folder)
            return
        }
        if let list = activeView as? FileListViewController, list.reloadChild(folder) { return }
        guard ItemListDiff.key(for: folder) == ItemListDiff.key(for: currentURL),
              shownFolder?.url.path == currentURL.path else { return }
        // 폴더 전체를 읽는 중이면 그 결과가 이 변경 전의 것일 수 있어 처음부터 다시 읽는다.
        let plan = isLoadingFolder ? ItemListPatch.Plan.reload
            : ItemListPatch.plan(changedNames: change.changedNames, directoryChanged: change.directoryChanged)
        switch plan {
        case .reload:
            refreshFolder()
        case .patch(let names):
            patchFolder(names)
        }
    }

    /// 바뀐 이름의 항목만 백그라운드에서 다시 읽고, 돌아오면 그때의 목록에 반영한다(고침이 겹쳐도 앞의 것을 잃지 않게).
    /// 그 사이 폴더 전체를 다시 읽기 시작했으면 버린다.
    private func patchFolder(_ names: Set<String>) {
        let url = currentURL
        let includeHidden = settings.showHiddenFiles
        let loader = self.loader
        let sizes = visibleSizeTable()
        let generation = loadGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var found: [String: FileItem] = [:]
            let items = names.compactMap { loader.item(at: url.appendingPathComponent($0)) }
            let filled = Self.fillingFolderSizes(items, in: url, from: sizes, waiting: false)
            for item in filled.items where includeHidden || !item.isHidden {
                found[ItemListDiff.key(for: item.url)] = item
            }
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation, !self.isLoadingFolder,
                      let shown = self.shownFolder, shown.url.path == url.path else { return }
                let patched = ItemListPatch.applying(names, to: shown.items, in: url) { found[ItemListDiff.key(for: $0)] }
                self.apply(.success(patched), for: url)
                if !filled.isComplete || sizes !== self.searchIndex?.folderSizes.table { self.refreshFolderSizes() }
            }
        }
    }

    // MARK: - 폴더 크기

    /// 화면에서 빠진 탭은 파일 변경을 받아도 색인 조회를 탭 복귀 때까지 미룬다.
    func visibleSizeTable() -> FolderSizeTable? {
        guard let table = searchIndex?.folderSizes.table else { return nil }
        guard isViewLoaded, view.superview != nil else {
            deferredFolderSizes = true
            return nil
        }
        return table
    }

    /// 색인으로 센 크기를 폴더 항목에 채우고, 폴더 전체의 크기(상태 줄)도 센다. 백그라운드에서 부른다(경로 풀기와 색인 잠금).
    /// `waiting`이 false면 색인을 고치는 중일 때 기다리지 않고 크기 없이 돌려준다(`isComplete`가 false).
    /// 그러면 부른 쪽이 목록을 먼저 보인 뒤 `refreshFolderSizes`로 다시 채운다.
    static func fillingFolderSizes(
        _ items: [FileItem], in folder: URL, from table: FolderSizeTable?, waiting: Bool = true
    ) -> (items: [FileItem], folderBytes: Int64?, isComplete: Bool, path: String?) {
        guard let table else { return (items, nil, true, nil) }
        let path = SearchIndexService.canonicalPath(folder)
        guard let filled = table.filling(items, inFolderAt: path, waiting: waiting) else { return (items, nil, false, path) }
        return (filled.items, filled.folderBytes, true, path)
    }

    /// 새로 센 폴더 크기를 보이는 목록과 상태 줄에 채운다. 목록은 바뀐 크기가 있을 때만 다시 그린다(선택·스크롤은 그대로).
    /// 색인이 바뀌었다는 것은 디스크가 바뀌었다는 뜻이라 남은 공간도 다시 읽는다.
    func refreshFolderSizes(changed: Set<String>? = nil) {
        guard !isShowingSearchResults, columnView == nil, let table = searchIndex?.folderSizes.table else { return }
        guard isViewLoaded, view.superview != nil, !isLoadingFolder, let shown = shownFolder else {
            deferredFolderSizes = true
            return
        }
        let paths = deferredFolderSizes ? nil : changed
        deferredFolderSizes = false
        (activeView as? FileListViewController)?.refreshExpandedSizes(changed: paths)
        if let paths, let displayedSizePath, !paths.contains(displayedSizePath) { return }
        statusBar.loadVolume(for: shown.url)
        let generation = loadGeneration
        let cachedPath = displayedSizePath
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let path = cachedPath ?? SearchIndexService.canonicalPath(shown.url)
            guard let filled = table.filling(shown.items, inFolderAt: path, waiting: true) else { return }
            let updates = zip(shown.items, filled.items).compactMap { $0.size == $1.size ? nil : $1 }
            DispatchQueue.main.async {
                guard let self, self.loadGeneration == generation, !self.isLoadingFolder,
                      self.searchIndex?.folderSizes.table === table, let current = self.shownFolder,
                      current.url == shown.url, current.items == shown.items else { return }
                self.displayedSizePath = path
                self.statusBar.folderBytes = filled.folderBytes
                if !updates.isEmpty {
                    if let list = self.activeView as? FileListViewController, list.sourceItems == shown.items,
                       list.updateSizeCells(updates, source: filled.items) {
                        self.shownFolder = (shown.url, filled.items)
                    } else {
                        self.apply(.success(filled.items), for: shown.url)
                        return
                    }
                }
                self.updateStatus()
            }
        }
    }

    func updateStatus() {
        let selection = activeView.selectedItems
        toolbar.setShareEnabled(!selection.isEmpty)
        guard !isShowingSearchResults else {
            statusLabel.stringValue = searchStatusText(selected: selection)
            return
        }
        if let error = columnView.map(\.folderError) ?? folderError {
            statusLabel.stringValue = error.localizedDescription
            return
        }
        let total = activeView.itemCount
        // 컬럼 보기에서는 앞 컬럼에서 고른 폴더(지금 폴더 자신)를 세지 않는다.
        let selected: [FileItem]
        if columnView != nil, let first = selection.first {
            // 컬럼 보기에서 선택 항목은 한 컬럼에만 속한다.
            let parent = first.url.deletingLastPathComponent()
            selected = ColumnChain.isSame(parent, currentURL) ? selection : []
        } else {
            selected = selection
        }
        statusLabel.stringValue = BrowserStatusText.items(
            total: total, selected: selected.count, selectedBytes: BrowserStatusText.selectedBytes(selected),
            folderBytes: columnView == nil && folderFilter?.matches == nil ? statusBar.folderBytes : nil)
    }
}
