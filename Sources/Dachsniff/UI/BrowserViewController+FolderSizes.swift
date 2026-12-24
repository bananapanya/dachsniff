import Foundation
import DachsniffCore

// MARK: - 폴더 크기
//
// 폴더 항목의 크기는 퀵서치 색인으로 센 값(`FolderSizeService`)을 읽는 김에 채운다. 그래서 목록의 크기 칸·크기순 정렬·
// 크기로 묶기가 폴더에도 그대로 된다. 색인이 아직 준비되지 않았거나 색인 밖(제외 폴더 등)이면 지금처럼 비어 있다.
// 표가 새로 나오면(색인이 바뀌면) 보이는 목록의 크기만 다시 채운다(`refreshFolderSizes`).
// 폴더를 여는 길은 색인 잠금을 기다리지 않는다: 색인을 고치는 중이면 목록을 크기 없이 먼저 보이고 곧바로 다시 채운다.

extension BrowserViewController {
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
                      current.url == shown.url else { return }
                // 세는 사이 목록이 바뀌었으면(파일 변경, 정렬) 지금 목록으로 다시 센다.
                guard current.items == shown.items else { return self.refreshFolderSizes() }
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
}
