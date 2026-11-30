import AppKit
import FinderPlusCore

/// 컬럼 보기의 끌어 놓기를 맡는 쪽(통합 단계에서 파일 작업과 연결한다).
///
/// 컬럼 보기는 대상 폴더만 정한다. 폴더 행 위에 놓으면 그 폴더, 빈 곳이나 파일 위에 놓으면 그 컬럼의 폴더다.
protocol ColumnDragDropDelegate: AnyObject {
    /// 끌기를 시작할 항목 하나의 대지 쓰기 객체. nil이면 그 항목은 끌 수 없다.
    func columnPasteboardWriter(for item: FileItem) -> NSPasteboardWriting?
    func columnValidateDrop(_ info: NSDraggingInfo, into folder: URL) -> NSDragOperation
    func columnAcceptDrop(_ info: NSDraggingInfo, into folder: URL) -> Bool
}

extension BrowserColumn {
    func registerDragTypes() {
        if dragDropDelegate == nil {
            tableView.unregisterDraggedTypes()
        } else {
            tableView.registerForDraggedTypes([.fileURL])
            tableView.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: false)
            tableView.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: true)
        }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let item = item(at: row) else { return nil }
        return dragDropDelegate?.columnPasteboardWriter(for: item)
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo,
        proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard let delegate = dragDropDelegate else { return [] }
        let folder = dropFolder(row: row, operation: dropOperation)
        if folder == nil {
            // 폴더 행이 아니면 컬럼 전체(그 컬럼의 폴더)를 대상으로 바꾼다.
            tableView.setDropRow(-1, dropOperation: .on)
        }
        return delegate.columnValidateDrop(info, into: folder ?? directory)
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
        row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        let folder = dropFolder(row: row, operation: dropOperation) ?? directory
        return dragDropDelegate?.columnAcceptDrop(info, into: folder) ?? false
    }

    private func dropFolder(row: Int, operation: NSTableView.DropOperation) -> URL? {
        guard operation == .on, let item = item(at: row), item.isBrowsable else { return nil }
        return item.url
    }
}
