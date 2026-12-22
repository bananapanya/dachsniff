import AppKit
import DachsniffCore

extension BrowserViewController {
    /// 화면을 떠날 때만 기록한다. 읽는 도중 다시 이동하면 아직 표시 중인 이전 폴더를 저장하지 않는다.
    func rememberPosition() {
        guard !isShowingSearchResults, folderFilter == nil, pendingPosition == nil,
              hasCurrentListing, let scroll = activeView.positionScrollView else { return }
        let origin = scroll.contentView.bounds.origin
        history.position = .init(mode: content.mode, horizontal: origin.x, vertical: origin.y,
                                 selection: activeView.selectionForHistory,
                                 expandedFolders: (activeView as? FileListViewController)?.expansionForHistory ?? [])
    }

    func visitDirectory(_ url: URL) {
        rememberPosition()
        history.visit(url)
    }

    func followHistory(_ direction: NavigationHistory.Direction, steps: Int = 1) {
        rememberPosition()
        let from = currentURL
        guard history.jump(direction, steps: steps) != nil else { return }
        // 저장된 선택이 없던 옛 이력은 기존 방식으로 방금 떠난 하위 폴더를 고른다.
        let fallback = direction == .back && history.position == nil ? from : nil
        showCurrentDirectory(selecting: fallback, restoring: history.position)
    }

    /// 지금 폴더의 목록이 화면에 있는지(읽는 중이거나 읽지 못했으면 아니다).
    var hasCurrentListing: Bool {
        if let columns = activeView as? ColumnViewController {
            guard let last = columns.columns.last, last.isLoaded, last.loadError == nil else { return false }
            return ColumnChain.isSame(last.directory, currentURL)
        }
        return shownFolder?.url.path == currentURL.path
    }

    /// 마지막 컬럼까지 읽은 뒤 한 번만 적용한다. 없어진 항목은 다시 생겨도 선택하지 않는다.
    func restorePositionIfReady() {
        guard let pending = pendingPosition, !isShowingSearchResults, hasCurrentListing else { return }
        guard pending.isWanted() else {
            pendingPosition = nil
            return
        }
        let position = pending.position
        if pendingSelection == nil, folderFilter == nil, position.mode == .list,
           let list = activeView as? FileListViewController {
            guard !isLoadingFolder, list.restoreTreeIfReady(position.expandedFolders) else { return }
        }
        pendingPosition = nil
        guard pendingSelection == nil, folderFilter == nil else { return }
        if !activeView.select(position.selection) { activeView.clearSelection() }
        guard position.mode == content.mode, let scroll = activeView.positionScrollView else { return }
        scroll.layoutSubtreeIfNeeded()
        scroll.documentView?.layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin = NSPoint(x: position.horizontal, y: position.vertical)
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }
}
