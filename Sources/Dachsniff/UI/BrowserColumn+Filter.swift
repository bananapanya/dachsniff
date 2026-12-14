import AppKit
import DachsniffCore

extension BrowserColumn {
    /// 다중 선택을 복원할 때 각 URL마다 전체 목록을 다시 훑지 않는다.
    func matchingRows(_ urls: [URL]) -> IndexSet {
        guard urls.count > 1 else { return IndexSet(urls.compactMap(row(for:))) }
        let keys = Set(urls.map(Self.key))
        return IndexSet(items.indices.filter { keys.contains(Self.key(items[$0].url)) })
    }
}

@MainActor
extension BrowserColumn: FolderFilterHost {
    var filterSource: [FileItem] { unfiltered ?? items }
    var orderedSource: [FileItem]? { nil }
    var isRenaming: Bool { interactions?.isRenaming == true }
    func redrawFilter() {
        let results = filterBar?.matches
        let urls = selectedItems.map(\.url)
        let original = unfiltered ?? items
        unfiltered = results == nil ? nil : original
        items = results ?? original
        tableView.reloadData()
        select(urls, notify: false)
    }
}
