import Foundation

/// 다른 칸에서 현재 보이는 탭만 전송 대상이다. 탭 번호와 폴더는 메뉴를 열었을 때를 기준으로 확인한다.
public struct PaneTransferDestination: Equatable {
    public let number: Int
    public let tabID: UUID
    public let folder: URL
}

extension PaneLayout {
    /// 검색 화면이나 원본이 이미 들어 있는 폴더로 보내지 않는다.
    public func transferDestinations(for sources: [URL], excluding searchTabs: Set<UUID>) -> [PaneTransferDestination] {
        guard paneCount > 1, !sources.isEmpty else { return [] }
        var candidates = panes.enumerated().compactMap { index, pane -> PaneTransferDestination? in
            let tab = pane.selectedTab
            guard pane.id != activePaneID, !searchTabs.contains(tab.id) else { return nil }
            return PaneTransferDestination(number: index + 1, tabID: tab.id, folder: tab.url)
        }
        // 메뉴를 검사할 때 디스크를 읽지 않는다. 심볼릭 링크 등 실제 경로 검사는 전송 엔진이 맡는다.
        var paths = Set(candidates.map { ItemListDiff.normalizedPath($0.folder.path) })
        for source in sources {
            paths.remove(ItemListDiff.normalizedPath(source.deletingLastPathComponent().path))
            if paths.isEmpty { return [] }
            let key = ItemListDiff.normalizedPath(source.path)
            for path in paths where path == key || path.hasPrefix(key + "/") {
                paths.remove(path)
            }
        }
        candidates.removeAll { !paths.contains(ItemListDiff.normalizedPath($0.folder.path)) }
        return candidates
    }
}
