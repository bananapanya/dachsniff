import AppKit
import DachsniffCore

/// 컬럼의 끌어 놓기. 판정과 작업 넘기기는 칸의 `FileItemInteractions`가 한다(목록·아이콘과 같은 규칙).
///
/// 폴더 행 위에 놓으면 그 폴더(행을 강조), 빈 곳이나 파일 위에 놓으면 그 컬럼의 폴더(컬럼 전체를 강조)다.
extension BrowserColumn {
    func registerDragTypes() {
        if interactions == nil {
            tableView.unregisterDraggedTypes()
        } else {
            tableView.registerForDraggedTypes([.fileURL])
            tableView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: false)
            tableView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: true)
        }
    }

    // MARK: - 끌기

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let item = item(at: row) else { return nil }
        return interactions?.pasteboardWriter(for: item)
    }

    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet
    ) {
        interactions?.draggingBegan()
    }

    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession,
        endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        interactions?.draggingEnded(session, operation: operation)
    }

    // MARK: - 놓기

    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo,
        proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard let target = interactions?.dropTarget(info, item: dropItem(row: row, operation: dropOperation), background: directory) else {
            return []
        }
        if !target.isItem {
            // 폴더 행이 아니면 컬럼 전체(그 컬럼의 폴더)를 대상으로 바꾼다.
            tableView.setDropRow(-1, dropOperation: .on)
        }
        return target.operation
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
        row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        interactions?.acceptDrop(info, item: dropItem(row: row, operation: dropOperation), background: directory) ?? false
    }

    private func dropItem(row: Int, operation: NSTableView.DropOperation) -> FileItem? {
        guard operation == .on, let item = item(at: row), item.isBrowsable else { return nil }
        return item
    }
}
