import AppKit

/// 사이드바 안에서 즐겨찾기 순서를 바꿀 때 쓰는 끌기 형식. 값은 옮기는 항목의 위치다.
private let favoriteDragType = NSPasteboard.PasteboardType("local.finderplus.sidebar-favorite")

// MARK: - 끌어다 놓기
//
// - 즐겨찾기 행은 끌어서 순서를 바꾼다. 앱 밖으로는 끌 수 없다.
// - 밖(Finder, 이후 파일 목록)에서 폴더를 끌어오면 놓은 위치에 즐겨찾기로 넣는다.
// - "위치" 묶음에는 놓을 수 없고, 볼륨은 끌 수 없다.

extension SidebarViewController {
    func configureDragAndDrop() {
        outlineView.registerForDraggedTypes([favoriteDragType, .fileURL])
        outlineView.setDraggingSourceOperationMask(.move, forLocal: true)
        outlineView.setDraggingSourceOperationMask([], forLocal: false)
        outlineView.draggingDestinationFeedbackStyle = .sourceList
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let item = item as? SidebarItem, item.isFavorite,
              let index = favoriteItems.firstIndex(where: { $0 === item }) else { return nil }
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(String(index), forType: favoriteDragType)
        return pasteboardItem
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        validateDrop info: NSDraggingInfo,
        proposedItem item: Any?,
        proposedChildIndex index: Int
    ) -> NSDragOperation {
        guard let target = insertionIndex(info, proposedItem: item, proposedChildIndex: index) else { return [] }

        let operation: NSDragOperation
        if draggedFavoriteIndex(info) != nil {
            operation = .move
        } else if !droppableFolders(info).isEmpty {
            operation = info.draggingSourceOperationMask.contains(.link) ? .link : .generic
        } else {
            return []
        }
        // 행 위에 놓아도 행 사이로 바꿔 삽입 위치 표시를 그린다.
        outlineView.setDropItem(favoritesGroup, dropChildIndex: target)
        return operation
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        acceptDrop info: NSDraggingInfo,
        item: Any?,
        childIndex index: Int
    ) -> Bool {
        guard let target = insertionIndex(info, proposedItem: item, proposedChildIndex: index) else { return false }

        if let source = draggedFavoriteIndex(info) {
            favorites.move(from: source, to: target)
            return true
        }

        // 여러 폴더를 놓으면 끌어온 순서대로 이어서 넣는다.
        var position = target
        for url in droppableFolders(info) {
            if favorites.add(url, at: position) {
                position += 1
            }
        }
        return position > target
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        draggingSession session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        // 끌기를 시작하며 바뀐 선택을 현재 위치로 되돌린다.
        applyCurrentSelection()
    }

    // MARK: - 도움 함수

    /// 즐겨찾기 목록 안의 삽입 위치(0...count). 즐겨찾기에 놓을 수 없는 곳이면 nil.
    private func insertionIndex(_ info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> Int? {
        guard let item = item as? SidebarItem else {
            // 묶음 사이(최상위): 첫 묶음 앞이면 맨 앞, 첫 묶음 뒤면 맨 끝.
            switch index {
            case 0: return 0
            case 1: return favoriteItems.count
            default: return nil
            }
        }
        if item === favoritesGroup {
            // 제목 위에 놓으면 맨 앞에 넣는다.
            return index == NSOutlineViewDropOnItemIndex ? 0 : min(index, favoriteItems.count)
        }
        guard item.isFavorite, let position = favoriteItems.firstIndex(where: { $0 === item }) else { return nil }

        // 행 위에 놓으면 행의 위쪽 절반은 앞, 아래쪽 절반은 뒤로 본다.
        let row = outlineView.row(forItem: item)
        let point = outlineView.convert(info.draggingLocation, from: nil)
        return point.y < outlineView.rect(ofRow: row).midY ? position : position + 1
    }

    /// 사이드바 안에서 끈 즐겨찾기의 위치.
    private func draggedFavoriteIndex(_ info: NSDraggingInfo) -> Int? {
        guard (info.draggingSource as? NSOutlineView) === outlineView,
              let value = info.draggingPasteboard.string(forType: favoriteDragType),
              let index = Int(value),
              favoriteItems.indices.contains(index) else { return nil }
        return index
    }

    /// 끌어온 것 중 즐겨찾기에 넣을 수 있는 폴더.
    private func droppableFolders(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        return urls.filter(favorites.canAdd)
    }
}
