import AppKit
import DachsniffCore

// MARK: - NSTableViewDataSource

extension FileListViewController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = tableView.sortDescriptors.first else { return }
        columns.userChangedSort(descriptor)
    }
}

// MARK: - NSTableViewDelegate

extension FileListViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if let section = rows.header(at: row) {
            return tableColumn == nil ? headerCell(for: section) : nil
        }
        guard let item = item(at: row),
              let column = columns.listColumn(for: tableColumn) else { return nil }

        let cell: NSView
        if column == .size, canMeasure(item) {
            cell = sizeButton(for: item)
        } else {
            let field = dequeueCell(for: column)
            configure(field, column: column, item: item)
            cell = field
        }
        cell.alphaValue = item.isHidden || interactions.isCut(item.url) ? 0.5 : 1
        return cell
    }

    /// 테마의 선택 강조·줄무늬를 그리는 행.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ThemedTableRowView(table: tableView)
    }

    /// 그룹 머리글 줄은 컬럼을 가로질러 한 칸으로 그린다(`viewFor`가 컬럼 없이 불린다).
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        rows.header(at: row) != nil
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        rows.header(at: row) == nil
    }

    func tableView(_ tableView: NSTableView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
        columns.allowsReorder(from: columnIndex, to: newColumnIndex)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        self.tableView.cancelPendingRename()
        previewService.refresh()
        onSelectionChange?()
    }

    /// 기본 비교는 자모로 들어온 한글("ㅎㅏㄴ")을 이름과 맞추지 못해 직접 찾는다.
    func tableView(_ tableView: NSTableView, nextTypeSelectMatchFromRow startRow: Int, toRow endRow: Int, for searchString: String) -> Int {
        TypeSelectBuffer.nextMatch(for: searchString, from: startRow, to: endRow, count: rows.count) { item(at: $0)?.name } ?? -1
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
        if column == .modified || column == .created { return FileDateCellView(identifier: identifier) }
        return FileCellFactory.makeCell(
            identifier: identifier,
            hasIcon: column == .name,
            alignment: column == .size ? .right : .left,
            trailingInset: column == .size ? 10 : 2
        )
    }

    private func configure(_ cell: NSTableCellView, column: ListColumn, item: FileItem) {
        if let dateCell = cell as? FileDateCellView {
            let date = column == .modified ? item.modifiedAt : item.createdAt
            dateCell.show(formatter.dateLabels(for: date), font: listFont)
        } else {
            cell.textField?.stringValue = formatter.text(for: column, item)
            cell.textField?.font = listFont
        }
        if column == .name {
            // 아이콘은 백그라운드에서 읽는다(멈추는 항목이 있다). 늦으면 종류 아이콘을 그리고 읽히면 `refreshDecorations`로 바꾼다.
            cell.imageView?.image = MetadataLookup.icons.icon(for: item)
            cell.toolTip = showsItemLocations ? item.url.deletingLastPathComponent().path : nil
            if let name = cell as? FileNameCellView {
                name.decorationStack.apply(interactions.decorations.decoration(for: item.url))
                let toggle: (() -> Void)? = canExpand(item) ? { [weak self] in self?.toggleTree(item) } : nil
                name.setTree(depth: rows.depth(of: item.url), expanded: expandedContents[item.url] != nil,
                             enabled: !showsItemLocations, toggle: toggle)
            }
        }
        cell.textField?.textColor = column == .name ? .labelColor : .secondaryLabelColor
    }

    /// 장식(태그 점·iCloud 상태, 늦게 읽힌 아이콘)이 바뀐 항목의 이름 칸만 고친다(행을 다시 읽지 않으므로 선택·이름 편집이 그대로다).
    /// 표는 화면 바로 밖의 행도 미리 만들어 두고 스크롤하면 그대로 보이므로, 보이는 행이 아니라 만들어진 행을 모두 고친다.
    func refreshDecorations(_ keys: Set<String>) {
        let index = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier(ListColumn.name.rawValue))
        guard index >= 0 else { return }
        tableView.enumerateAvailableRowViews { view, row in
            guard let item = item(at: row), keys.contains(ItemListDiff.key(for: item.url)),
                  let cell = view.view(atColumn: index) as? FileNameCellView else { return }
            cell.decorationStack.apply(interactions.decorations.decoration(for: item.url))
            cell.imageView?.image = MetadataLookup.icons.icon(for: item)
        }
    }

    private func headerCell(for section: ItemSection) -> NSView {
        let header = tableView.makeView(withIdentifier: FileSectionHeaderView.reuseID, owner: self) as? FileSectionHeaderView
            ?? FileSectionHeaderView(frame: .zero)
        header.configure(title: section.title, count: section.items.count)
        return header
    }
}
