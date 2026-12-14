import AppKit
import DachsniffCore

// MARK: - NSTableViewDataSource, NSTableViewDelegate

extension BrowserColumn: NSTableViewDataSource, NSTableViewDelegate {
    static func rowHeight(for font: NSFont) -> CGFloat {
        max(20, ceil(font.pointSize) + 8)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let item = item(at: row) else { return nil }
        let cell = tableView.makeView(withIdentifier: ColumnCellView.identifier, owner: self) as? ColumnCellView
            ?? ColumnCellView(frame: .zero)
        cell.configure(
            name: item.name,
            icon: MetadataLookup.icons.icon(for: item),
            isFolder: item.isBrowsable,
            isDimmed: isDimmed(item),
            font: font)
        cell.decorationStack.apply(interactions?.decorations.decoration(for: item.url))
        return cell
    }

    private func isDimmed(_ item: FileItem) -> Bool {
        item.isHidden || cutKeys.contains(Self.key(item.url)) || interactions?.isCut(item.url) == true
    }

    func refreshCutState() {
        tableView.updateFileDimming { row in self.item(at: row).map(self.isDimmed) }
    }

    /// 테마의 선택 강조를 그리는 행.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ThemedTableRowView(table: tableView)
    }

    /// 장식이 바뀐 항목의 보이는 칸만 고친다.
    func refreshDecorations(_ keys: Set<String>) {
        let visible = tableView.rows(in: tableView.visibleRect)
        for row in visible.lowerBound..<visible.upperBound {
            guard let item = item(at: row), keys.contains(ItemListDiff.key(for: item.url)),
                  let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? ColumnCellView else { continue }
            cell.decorationStack.apply(interactions?.decorations.decoration(for: item.url))
            cell.imageView?.image = MetadataLookup.icons.icon(for: item)
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingSelection else { return }
        onSelectionChange?(self)
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        item(at: row)?.name
    }
}
