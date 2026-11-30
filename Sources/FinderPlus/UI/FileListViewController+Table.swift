import AppKit
import FinderPlusCore

// MARK: - NSTableViewDataSource

extension FileListViewController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        itemCount
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = tableView.sortDescriptors.first else { return }
        columns.userChangedSort(descriptor)
    }
}

// MARK: - NSTableViewDelegate

extension FileListViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let item = item(at: row),
              let column = columns.listColumn(for: tableColumn) else { return nil }

        let cell = dequeueCell(for: column)
        configure(cell, column: column, item: item)
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
        columns.allowsReorder(from: columnIndex, to: newColumnIndex)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        self.tableView.cancelPendingRename()
        previewService.refresh()
        onSelectionChange?()
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        item(at: row)?.name
    }

    /// 이름 칸 셀. 그 자리 이름 변경에 쓴다.
    func nameCell(atRow row: Int) -> NSTableCellView? {
        let index = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier(ListColumn.name.rawValue))
        guard index >= 0 else { return nil }
        return tableView.view(atColumn: index, row: row, makeIfNecessary: true) as? NSTableCellView
    }

    private func dequeueCell(for column: ListColumn) -> NSTableCellView {
        let identifier = NSUserInterfaceItemIdentifier(column.rawValue)
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            return reused
        }
        return FileCellFactory.makeCell(
            identifier: identifier,
            hasIcon: column == .name,
            alignment: column == .size ? .right : .left
        )
    }

    private func configure(_ cell: NSTableCellView, column: ListColumn, item: FileItem) {
        cell.textField?.stringValue = formatter.text(for: column, item)
        if column == .name {
            cell.imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
            cell.toolTip = showsItemLocations ? item.url.deletingLastPathComponent().path : nil
        }
        cell.textField?.textColor = column == .name ? .labelColor : .secondaryLabelColor
        // 숨김 항목과 잘라낸(⌘X) 항목은 흐리게 그린다(Finder와 같다).
        let isDimmed = item.isHidden || (isCut?(item.url) ?? false)
        cell.alphaValue = isDimmed ? 0.5 : 1
    }
}
