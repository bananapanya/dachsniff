import Foundation
import DachsniffCore

// MARK: - 폴더 읽기
//
// 폴더 목록은 백그라운드에서 읽고 결과만 메인 스레드에서 화면에 반영한다(`apply`). 컬럼 보기는 컬럼이 스스로 읽는다.
// 읽는 동안의 변경은 `+LiveRefresh`가 모아 두었다가 읽기가 끝나면 이어서 반영한다.
// 읽기가 길어지면 앞 폴더의 목록을 비운다. 경로 바는 새 폴더인데 앞 폴더의 파일이 보이고 골라지지 않게.

extension BrowserViewController {
    /// 검색 결과와 컬럼은 별도 목록을 갖는다. 이전 폴더의 전체 배열과 크기 조회를 붙들지 않는다.
    func discardFolderListing() {
        loadGeneration += 1
        folderLoad?.cancel()
        folderLoad = nil
        isLoadingFolder = false
        reloadsAfterLoad = false
        changeWhileLoading = nil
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
        changeWhileLoading = nil
        patchQueue = DispatchQueue(label: "Dachsniff.FolderPatch", qos: .userInitiated)
        // 읽기보다 먼저 지켜보기 시작해야 읽는 사이의 변경을 놓치지 않는다.
        updateWatchedFolders()
        if shownFolder?.url.path != url.path {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.staleListLimit) { [weak self] in
                guard let self, self.loadGeneration == generation, self.isLoadingFolder else { return }
                self.showLoading(url)
            }
        }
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
                self.applyChangesWhileLoading(since: started)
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

    /// 앞 폴더의 목록을 남겨 두는 시간. 금방 읽히는 폴더에서 빈 목록이 깜박이지 않게 한다.
    static var staleListLimit: TimeInterval = 0.2

    private func showLoading(_ url: URL) {
        interactions.folderURL = url
        shownFolder = nil
        folderError = nil
        activeView.show([], keepingState: false)
        updateStatus()
    }

    func reloadLater(after started: TimeInterval) {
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
            if !isSameFolder { noteAutomaticSelection() }
            restorePositionIfReady()
            applyPendingSelection()
            updateStatus()
            updatePreviewPane()
        case .failure(let error):
            pendingPosition = nil
            shownFolder = (url, [])
            folderError = error
            activeView.show([], keepingState: false)
            updateStatus()
        }
        updateWatchedFolders()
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
        if isLoadingFolder, shownFolder == nil {
            statusLabel.stringValue = "읽는 중…"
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
