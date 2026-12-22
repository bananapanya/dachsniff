import AppKit
import DachsniffCore

/// 사이드바 안에서 즐겨찾기 순서를 바꿀 때 쓰는 끌기 형식. 값은 옮기는 항목의 위치다.
private let favoriteDragType = NSPasteboard.PasteboardType("local.dachsniff.sidebar-favorite")

// MARK: - 끌어다 놓기
//
// - 즐겨찾기 행은 끌어서 순서를 바꾼다. 앱 밖으로는 끌 수 없다.
// - 파일 목록·Finder에서 끌어온 항목을 즐겨찾기나 볼륨 행 "위에" 놓으면 그 폴더로 옮기거나 복사한다
//   (Finder 규칙, `FileDropPlanner`). 행이 강조된다.
// - 폴더를 즐겨찾기 행 "사이"에 놓으면 그 위치에 즐겨찾기로 넣는다.
// - "위치" 묶음의 행 사이에는 놓을 수 없고, 볼륨은 끌 수 없다.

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
        if let (_, intent) = fileTransferTarget(info, proposedItem: item, proposedChildIndex: index) {
            // 행 위에 그대로 둔다: 그 행이 강조된다.
            return FileDragSupport.operation(for: intent, mask: info.draggingSourceOperationMask)
        }
        guard let target = insertionIndex(info, proposedItem: item, proposedChildIndex: index) else { return [] }

        let operation: NSDragOperation
        if draggedFavoriteIndex(info) != nil {
            operation = .move
        } else if hasDroppableFolder(info) {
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
        if let (folder, intent) = fileTransferTarget(info, proposedItem: item, proposedChildIndex: index, isDropping: true) {
            onDropFiles?(FileDragSupport.fileURLs(info), folder, intent)
            return true
        }
        guard let target = insertionIndex(info, proposedItem: item, proposedChildIndex: index) else { return false }

        if let source = draggedFavoriteIndex(info) {
            favorites.move(from: source, to: target)
            return true
        }

        // 여러 폴더를 놓으면 끌어온 순서대로 이어서 넣는다.
        var position = target
        for url in FileDragSupport.fileURLs(info) {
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

    /// 파일을 즐겨찾기·볼륨 행 바로 위에 놓는 경우의 대상 폴더와 복사·이동.
    /// 행 사이, 사라진 즐겨찾기, 놓을 수 없는 조합(폴더를 그 자신에)이면 nil(즐겨찾기 추가로 본다).
    private func fileTransferTarget(
        _ info: NSDraggingInfo,
        proposedItem item: Any?,
        proposedChildIndex index: Int,
        isDropping: Bool = false
    ) -> (URL, TransferIntent)? {
        guard index == NSOutlineViewDropOnItemIndex, draggedFavoriteIndex(info) == nil,
              let row = item as? SidebarItem, !row.isGroup, !row.isMissing, let folder = row.url,
              let intent = FileDragSupport.decision(info, into: folder, isDropping: isDropping).intent else { return nil }
        return (folder, intent)
    }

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

    /// 끌어온 것 중 즐겨찾기에 넣을 수 있는 폴더가 있는지. 마우스가 움직일 때마다 묻는다.
    private func hasDroppableFolder(_ info: NSDraggingInfo) -> Bool {
        if let checkedDrag, checkedDrag.sequence == info.draggingSequenceNumber { return checkedDrag.hasFolder }
        let hasFolder = FileDragSupport.fileURLs(info).contains(where: favorites.canAdd)
        checkedDrag = (info.draggingSequenceNumber, hasFolder)
        return hasFolder
    }
}
