import AppKit
import FinderPlusCore

// MARK: - 끌어 놓기
//
// 끌기: 선택한 항목을 파일 URL로 끈다. 다른 칸, 탭, 사이드바, Finder와 다른 앱에 놓을 수 있다.
// 놓기: 폴더 행 위에 놓으면 그 폴더(행을 강조), 그 밖의 곳은 이 목록의 폴더(목록 전체를 강조).
// 이동·복사는 Finder 규칙(`FileDropPlanner`)을 따르고 실제 작업은 `onDropFiles`를 받은 쪽이 한다.

extension FileListViewController {
    func configureDragAndDrop() {
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: false)
        tableView.setDraggingSourceOperationMask(FileDragSupport.sourceOperations, forLocal: true)
        tableView.draggingDestinationFeedbackStyle = .regular
    }

    // MARK: - 끌기

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard !isRenaming, let item = item(at: row) else { return nil }
        return item.url as NSURL
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        self.tableView.didBeginDrag = true
        self.tableView.cancelPendingRename()
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // 앱 안에 놓은 경우는 놓은 쪽이 작업을 큐에 넣었고, 끝나면 목록이 다시 읽힌다.
        if operation.contains(.delete) {
            let urls = session.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
            ) as? [URL] ?? []
            if !urls.isEmpty { onDragToTrash?(urls) }
        } else if operation.contains(.move) || operation.contains(.generic) {
            onDragMovedOutside?()
        }
    }

    // MARK: - 놓기

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        guard !isRenaming, let (folder, intent) = dropTarget(info, row: row, dropOperation: dropOperation) else {
            return []
        }
        if let targetRow = folderRow(row, dropOperation), item(at: targetRow)?.url == folder {
            tableView.setDropRow(targetRow, dropOperation: .on)
        } else {
            // 목록 전체를 강조한다: 지금 폴더에 넣는다.
            tableView.setDropRow(-1, dropOperation: .on)
        }
        return FileDragSupport.operation(for: intent, mask: info.draggingSourceOperationMask)
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        guard let (folder, intent) = dropTarget(info, row: row, dropOperation: dropOperation) else { return false }
        let urls = FileDragSupport.fileURLs(info)
        onDropFiles?(urls, folder, intent)
        return true
    }

    /// 놓을 폴더와 복사·이동. 폴더 행이 받지 않으면(예: 폴더를 그 자신 위에) 목록의 폴더로 다시 본다.
    private func dropTarget(
        _ info: NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> (URL, TransferIntent)? {
        if let targetRow = folderRow(row, dropOperation), let folder = item(at: targetRow)?.url,
           let intent = FileDragSupport.decision(info, into: folder).intent {
            return (folder, intent)
        }
        guard let folder = folderURL, let intent = FileDragSupport.decision(info, into: folder).intent else {
            return nil
        }
        return (folder, intent)
    }

    /// 행 위에 놓았고 그 행이 들어갈 수 있는 폴더면 그 행.
    private func folderRow(_ row: Int, _ dropOperation: NSTableView.DropOperation) -> Int? {
        guard dropOperation == .on, let item = item(at: row), item.isBrowsable else { return nil }
        return row
    }
}
