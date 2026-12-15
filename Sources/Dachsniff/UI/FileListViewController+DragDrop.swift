import AppKit
import DachsniffCore

// MARK: - 끌어 놓기
//
// 끌기: 선택한 항목을 파일 URL로 끈다. 다른 칸, 탭, 사이드바, Finder와 다른 앱에 놓을 수 있다.
// 놓기: 폴더 행 위에 놓으면 그 폴더(행을 강조), 그 밖의 곳은 지금 폴더(목록 전체를 강조).
// 판정과 작업 넘기기는 모든 보기 방식이 같이 쓰는 `FileItemInteractions`가 한다.

extension FileListViewController {
    func configureDragAndDrop() {
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: false)
        tableView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: true)
        tableView.draggingDestinationFeedbackStyle = .regular
    }

    // MARK: - 끌기

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        item(at: row).flatMap(interactions.pasteboardWriter(for:))
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        self.tableView.didBeginDrag = true
        self.tableView.cancelPendingRename()
        interactions.draggingBegan()
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        interactions.draggingEnded(session, operation: operation)
    }

    // MARK: - 놓기

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        let folderItem = folderItem(row, dropOperation)
        guard let target = interactions.dropTarget(info, item: folderItem, background: interactions.folderURL) else {
            return []
        }
        if target.isItem {
            tableView.setDropRow(row, dropOperation: .on)
        } else {
            // 목록 전체를 강조한다: 지금 폴더에 넣는다.
            tableView.setDropRow(-1, dropOperation: .on)
        }
        return target.operation
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        interactions.acceptDrop(info, item: folderItem(row, dropOperation), background: interactions.folderURL)
    }

    /// 행 위에 놓았고 그 행이 들어갈 수 있는 폴더면 그 항목.
    private func folderItem(_ row: Int, _ dropOperation: NSTableView.DropOperation) -> FileItem? {
        guard dropOperation == .on, let item = item(at: row), item.isBrowsable else { return nil }
        return item
    }
}
