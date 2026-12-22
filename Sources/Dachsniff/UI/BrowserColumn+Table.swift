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

    /// 장식이 바뀐 항목의 칸만 고친다. 화면 바로 밖에 미리 만들어 둔 행도 고친다.
    func refreshDecorations(_ keys: Set<String>) {
        tableView.enumerateAvailableRowViews { view, row in
            guard let item = item(at: row), keys.contains(ItemListDiff.key(for: item.url)),
                  let cell = view.view(atColumn: 0) as? ColumnCellView else { return }
            cell.decorationStack.apply(interactions?.decorations.decoration(for: item.url))
            cell.imageView?.image = MetadataLookup.icons.icon(for: item)
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingSelection else { return }
        onSelectionChange?(self)
    }

    /// 목록 보기와 같다(자모로 들어온 한글도 찾는다).
    func tableView(_ tableView: NSTableView, nextTypeSelectMatchFromRow startRow: Int, toRow endRow: Int, for searchString: String) -> Int {
        TypeSelectBuffer.nextMatch(for: searchString, from: startRow, to: endRow, count: items.count) { item(at: $0)?.name } ?? -1
    }
}
