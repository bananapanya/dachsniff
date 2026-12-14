import AppKit
import DachsniffCore

extension FileListViewController {
    /// 대개 이름순 목록이므로 크기만 바뀌면 트리 전체를 다시 만들지 않는다.
    func updateSizeCells(_ changes: [FileItem], source: [FileItem]? = nil) -> Bool {
        guard viewSettings.sortKey != .size, viewSettings.grouping == .none, filterBar == nil,
              !interactions.isRenaming, !showsItemLocations,
              let indices = rows.updateFolderSizes(changes) else { return false }
        if let source { sourceItems = source }
        cancelStaleSizeRequest()
        let column = tableView.column(withIdentifier: .init(ListColumn.size.rawValue))
        if column >= 0, !indices.isEmpty {
            tableView.reloadData(forRowIndexes: indices, columnIndexes: IndexSet(integer: column))
        }
        if !indices.isDisjoint(with: tableView.selectedRowIndexes) { onSelectionChange?() }
        return true
    }

    func canMeasure(_ item: FileItem) -> Bool {
        item.isDirectory && !item.isLink && item.size == nil && !showsItemLocations
    }

    /// 크기를 모르는 폴더에만 단추를 둔다. 행이 재활용돼도 누르는 순간의 항목을 읽는다.
    func sizeButton(for item: FileItem) -> NSButton {
        let identifier = NSUserInterfaceItemIdentifier("measureFolder")
        let button = tableView.makeView(withIdentifier: identifier, owner: self) as? NSButton ?? NSButton()
        button.identifier = identifier
        button.target = self
        button.action = #selector(measureClickedFolder(_:))
        button.isBordered = false
        button.alignment = .right
        button.font = listFont
        let running = sizeRequest?.item.url == item.url
        button.title = running ? "계산 중…" : "--"
        button.toolTip = running ? "다시 클릭하거나 Esc 키를 눌러 계산 취소" : "이 폴더의 크기만 계산"
        button.setAccessibilityLabel("\(item.name) \(running ? "크기 계산 취소" : "크기 계산")")
        return button
    }

    @objc private func measureClickedFolder(_ sender: NSButton) {
        guard let item = item(at: tableView.row(for: sender)), canMeasure(item),
              !interactions.isRenaming else { return }
        focus()
        let same = sizeRequest?.item.url == item.url
        cancelSizeRequest()
        if same { return }
        let id = UUID()
        let task = FolderSizeCalculator().start(item.url, forListing: true, progressInterval: .infinity, onProgress: { _ in }) {
            [weak self] result in
            guard let self, self.sizeRequest?.id == id else { return }
            self.sizeRequest = nil
            self.refreshSizeCell(item.url)
            guard let row = self.row(of: item.url), self.item(at: row) == item,
                  case .finished(let totals) = result else { return }
            guard totals.unreadableCount == 0 else {
                self.onSizeFailure?("‘\(item.name)’ 안에 읽을 수 없는 항목이 있어 크기를 표시할 수 없습니다.")
                return
            }
            if self.rows.depth(of: item.url) == 0 {
                self.onMeasuredSize?(item, totals.bytesOnDisk)
            } else {
                let parent = item.url.deletingLastPathComponent()
                guard let offset = self.expandedContents[parent]?.firstIndex(of: item) else { return }
                self.expandedContents[parent]?[offset] = item.with(size: totals.bytesOnDisk)
                self.redrawTree()
            }
        }
        sizeRequest = (id, item, task)
        refreshSizeCell(item.url)
    }

    @discardableResult
    func cancelSizeRequest() -> Bool {
        guard let request = sizeRequest else { return false }
        request.task.cancel()
        sizeRequest = nil
        refreshSizeCell(request.item.url)
        return true
    }

    func cancelStaleSizeRequest() {
        guard let request = sizeRequest else { return }
        if let row = row(of: request.item.url), item(at: row) == request.item { return }
        cancelSizeRequest()
    }

    private func refreshSizeCell(_ url: URL) {
        let column = tableView.column(withIdentifier: .init(ListColumn.size.rawValue))
        guard column >= 0, let row = row(of: url) else { return }
        tableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: column))
    }
}
