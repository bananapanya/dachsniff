import AppKit
import FinderPlusCore

// MARK: - 최근 서버 목록
//
// 한 번 누르면 입력란에 채우고, 두 번 누르면(또는 Return) 바로 연결한다.

extension ConnectToServerViewController: NSTableViewDataSource, NSTableViewDelegate {
    func configureTable() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("server"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 20
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(connectToDoubleClickedRecent(_:))
        tableView.setAccessibilityLabel("최근 서버 목록")
    }

    func recentsChanged() {
        tableView.reloadData()
        emptyLabel.isHidden = !recents.items.isEmpty
        removeButton.isEnabled = !isBusy && tableView.selectedRow >= 0
        clearButton.isEnabled = !isBusy && !recents.items.isEmpty
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        recents.items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("serverCell")
        let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView) ?? makeCell(identifier)
        cell.textField?.stringValue = recents.items[row]
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        removeButton.isEnabled = !isBusy && row >= 0
        guard recents.items.indices.contains(row) else { return }
        fill(recents.items[row])
    }

    private func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingMiddle
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    @objc func connectToDoubleClickedRecent(_ sender: Any?) {
        let row = tableView.clickedRow
        guard recents.items.indices.contains(row) else { return }
        fill(recents.items[row])
        connect()
    }

    @objc func removeSelectedRecent(_ sender: Any?) {
        let row = tableView.selectedRow
        guard recents.items.indices.contains(row) else { return }
        recents.remove(recents.items[row])
    }

    @objc func clearRecents(_ sender: Any?) {
        recents.clear()
    }
}
