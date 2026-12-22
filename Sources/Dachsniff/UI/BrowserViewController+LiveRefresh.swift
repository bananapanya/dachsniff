import Foundation
import DachsniffCore

// MARK: - 실시간 갱신
//
// 이 탭이 보고 있는 폴더(컬럼 보기면 보이는 모든 폴더 컬럼)를 `DirectoryWatcher`로 지켜본다.
// 이 앱이든 다른 앱이든 내용이 바뀌면:
// - 바뀐 이름이 몇 개뿐이면 그 항목만 다시 읽어 목록을 고치고(`ItemListPatch`), 아니면 폴더를 다시 읽는다.
// - 화면은 같은 폴더를 다시 받은 것으로 보고(`keepingState`) 바뀐 곳만 다시 그린다. 선택·스크롤·이름 편집이 그대로다.
// - 컬럼 보기는 바뀐 폴더의 컬럼만 다시 읽는다.
// 태그 점·iCloud 상태(장식)는 바뀐 이름만 다시 읽는다(`ItemDecorationController`).
// 검색 결과를 보는 동안은 지켜보지 않는다(결과는 작업 알림으로 고친다). FSEvents가 오지 않는 볼륨을 위해
// 파일 작업 뒤 다시 읽기(`+FileOperations`)는 그대로 둔다.

extension BrowserViewController {
    /// 지켜볼 폴더를 지금 화면에 맞춘다(폴더 목록을 반영할 때, 컬럼이 바뀔 때, 검색을 시작·끝낼 때).
    func updateWatchedFolders() {
        if isShowingSearchResults {
            watcher.watch([])
        } else if let columns = columnView {
            watcher.watch(columns.columnDirectories)
        } else {
            // 뒤로 가서 곧 펼칠 폴더도 읽기 전부터 지켜본다.
            let expanding = pendingPosition?.position.expandedFolders ?? []
            watcher.watch([currentURL] + ((activeView as? FileListViewController)?.expandedFolders ?? []) + expanding)
        }
    }

    func folderDidChange(_ folder: URL, _ change: DirectoryWatcher.Change) {
        guard !isShowingSearchResults else { return }
        // 태그(xattr)만 바뀐 경우도 여기로 온다. 목록은 그대로여도 장식은 다시 읽는다.
        if change.directoryChanged {
            interactions.decorations.invalidateAll(in: folder)
        } else {
            let urls = change.changedNames.map { folder.appendingPathComponent($0, isDirectory: false) }
            interactions.decorations.invalidate(urls)
            // 많이 바뀌었으면 대부분 내용만 바뀐 것이라, 아이콘까지 모두 다시 읽지 않는다(⌘R이 다시 읽는다).
            if urls.count <= ItemListPatch.maxPatchedNames { MetadataLookup.icons.refresh(urls.map(\.path)) }
        }
        guard !defersListing() else { return }
        if let columns = columnView {
            columns.reloadColumn(folder)
            return
        }
        // 펼쳐 둔 폴더로 들어가는 동안에는 그 폴더가 앞 목록에도 있다. 지금 폴더인지부터 본다.
        guard ItemListDiff.key(for: folder) == ItemListDiff.key(for: currentURL) else {
            (activeView as? FileListViewController)?.reloadChild(folder)
            return
        }
        guard !isLoadingFolder else {
            // 이 변경이 읽는 중인 결과에 들어 있을지 알 수 없다.
            changeWhileLoading = changeWhileLoading ?? .init()
            changeWhileLoading?.merge(change)
            return
        }
        guard shownFolder?.url.path == currentURL.path else { return }
        switch plan(for: change) {
        case .reload: refreshFolder()
        case .patch(let names): patchFolder(names)
        }
    }

    /// 읽지 못한 폴더에는 고칠 목록이 없으므로 다시 읽는다.
    private func plan(for change: DirectoryWatcher.Change) -> ItemListPatch.Plan {
        folderError == nil
            ? ItemListPatch.plan(changedNames: change.changedNames, directoryChanged: change.directoryChanged) : .reload
    }

    /// 읽는 동안 온 변경을 반영한다. 다시 읽어야 하면 앞 읽기에 걸린 만큼 쉰다.
    func applyChangesWhileLoading(since started: TimeInterval) {
        let change = changeWhileLoading
        changeWhileLoading = nil
        if reloadsAfterLoad { return reloadLater(after: started) }
        guard let change else { return }
        switch plan(for: change) {
        case .reload: reloadLater(after: started)
        case .patch(let names): patchFolder(names)
        }
    }

    /// 바뀐 이름의 항목만 백그라운드에서 다시 읽고, 돌아오면 그때의 목록에 반영한다(고침이 겹쳐도 앞의 것을 잃지 않게).
    /// 먼저 읽은 것이 나중에 도착해 새것을 덮지 않도록 순서대로 읽는다. 그 사이 폴더 전체를 다시 읽기 시작했으면 버린다.
    private func patchFolder(_ names: Set<String>) {
        let url = currentURL
        let includeHidden = settings.showHiddenFiles
        let loader = self.loader
        let sizes = visibleSizeTable()
        let generation = loadGeneration
        patchQueue.async { [weak self] in
            var found: [String: FileItem] = [:]
            let items = names.compactMap { loader.item(named: $0, in: url) }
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
}
