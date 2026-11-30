import AppKit
import FinderPlusCore

// MARK: - NSTableViewDataSource, NSTableViewDelegate

extension BrowserColumn: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let item = item(at: row) else { return nil }
        let cell = tableView.makeView(withIdentifier: ColumnCellView.identifier, owner: self) as? ColumnCellView
            ?? ColumnCellView(frame: .zero)
        cell.configure(
            name: item.name,
            icon: FilePreviewImages.icon(for: item.url),
            isFolder: item.isBrowsable,
            isDimmed: item.isHidden || cutKeys.contains(Self.key(item.url)) || interactions?.isCut(item.url) == true,
            font: font)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingSelection else { return }
        onSelectionChange?(self)
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        item(at: row)?.name
    }
}
