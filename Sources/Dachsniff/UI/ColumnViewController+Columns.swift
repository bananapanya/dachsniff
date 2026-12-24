import AppKit
import DachsniffCore

// MARK: - 컬럼 줄 관리, 선택에 따른 갱신, 키보드

extension ColumnViewController {
    /// 계획대로 컬럼을 맞춘다. 앞 컬럼마다 다음 컬럼의 폴더를 선택해 둔다(알리지 않는다).
    func apply(_ plan: ColumnChain.Plan) {
        let hadFocus = isFocusInside
        removeColumns(after: plan.reusableCount - 1)
        for directory in plan.directories.dropFirst(plan.reusableCount) {
            appendColumn(directory)
        }
        for (index, column) in columns.enumerated() {
            if index + 1 < columns.count {
                column.select([columns[index + 1].directory], notify: false)
            } else {
                column.deselectAll(notify: false)
            }
        }
        activeIndex = max(columns.count - 1, 0)
        reportedPath = columnPath
        layoutColumns()
        revealLastColumn()
        if hadFocus { focus() }
        previewService.refresh()
        onSelectionChange?()
    }

    /// `index`보다 뒤의 컬럼과 미리보기 컬럼을 없앤다. `index`가 -1이면 모두 없앤다.
    func removeColumns(after index: Int) {
        while columns.count > max(index + 1, 0) {
            columns.removeLast().view.removeFromSuperview()
        }
        previewColumn?.removeFromSuperview()
        previewColumn = nil
        activeIndex = max(min(activeIndex, columns.count - 1), 0)
    }

    func appendColumn(_ directory: URL) {
        let column = BrowserColumn(directory: directory, width: defaultColumnWidth, sort: (sortKey, sortAscending))
        column.font = .systemFont(ofSize: textSize)
        column.cutKeys = Set(cutURLs.map(BrowserColumn.key))
        column.tableView.menu = contextMenu
        column.tableView.menuTarget = menuTarget
        column.interactions = interactions
        bind(column)
        strip.addSubview(column.view)
        columns.append(column)
        column.load(using: loader, includeHidden: showsHiddenFiles)
        onColumnTableCreated?(column.tableView, directory)
    }

    func addPreview(_ item: FileItem) {
        let preview = ColumnPreviewView(item: item)
        strip.addSubview(preview)
        previewColumn = preview
    }

    private func bind(_ column: BrowserColumn) {
        column.onSelectionChange = { [weak self] column in
            self?.columnSelectionDidChange(column)
        }
        column.onDoubleClick = { [weak self] _, item in
            self?.open(item)
        }
        column.onKeyCommand = { [weak self] column, command in
            self?.handle(command, in: column) ?? false
        }
        column.onFocus = { [weak self] column in
            guard let self, let index = self.columns.firstIndex(where: { $0 === column }) else { return }
            self.activate(index)
        }
        column.onLoad = { [weak self] column, selectionChanged in
            guard let self, self.columns.contains(where: { $0 === column }) else { return }
            column.filterBar?.refresh(restarting: false)
            defer { self.onColumnLoad?(column.directory) }
            if column.autoSizesWidth {
                column.autoSizesWidth = false
                self.autoSize(column)
            }
            if selectionChanged {
                self.columnSelectionDidChange(column)
            } else if column === self.columns.last {
                self.refreshPreviewedItem()
                self.onSelectionChange?()
            }
        }

        var startWidths: [CGFloat] = []
        column.handle.onBeginDrag = { [weak self] in
            startWidths = self?.columns.map(\.width) ?? []
        }
        column.handle.onDrag = { [weak self, weak column] delta, allColumns in
            guard let self, let column, let index = self.columns.firstIndex(where: { $0 === column }),
                  startWidths.indices.contains(index) else { return }
            self.resize(index: index, from: startWidths, by: delta, allColumns: allColumns)
        }
        column.handle.onDoubleClick = { [weak self, weak column] in
            guard let column else { return }
            self?.fitWidth(of: column)
        }
    }

    // MARK: - 선택

    /// 키 입력을 받는 컬럼을 바꾼다. 명령의 대상도 그 컬럼에서 고른 것으로 바뀌므로 알린다.
    private func activate(_ index: Int) {
        guard activeIndex != index else { return }
        activeIndex = index
        previewService.refresh()
        onSelectionChange?()
    }

    /// 사용자가 컬럼 하나의 선택을 바꿨을 때: 그 오른쪽을 다시 만든다.
    func columnSelectionDidChange(_ column: BrowserColumn) {
        guard let index = columns.firstIndex(where: { $0 === column }) else { return }
        let hadFocus = isFocusInside
        let follower = ColumnFollower(selection: column.selectedItems)
        if case .directory = follower {
            onBeforeColumnChange?()
        } else if index < columns.count - 1 {
            onBeforeColumnChange?()
        }
        removeColumns(after: index)
        switch follower {
        case .directory(let url): appendColumn(url)
        case .preview(let item): if showsPreviewColumn { addPreview(item) }
        case .none: break
        }
        activeIndex = index
        layoutColumns()
        revealLastColumn()
        if hadFocus && !isFocusInside { focus() }
        notifyPathIfChanged()
        previewService.refresh()
        onSelectionChange?()
    }

    /// "미리보기 표시"를 바꿨을 때 마지막 선택에 맞춰 미리보기 컬럼을 붙이거나 뗀다.
    func refreshFollowers() {
        previewColumn?.removeFromSuperview()
        previewColumn = nil
        if showsPreviewColumn, let last = columns.last,
           case .preview(let item) = ColumnFollower(selection: last.selectedItems) {
            addPreview(item)
        }
        layoutColumns()
    }

    /// 미리보기 컬럼의 파일이 그 자리에서 바뀌었으면 새 내용으로 고친다.
    private func refreshPreviewedItem() {
        guard let previewColumn, let item = columns.last?.selectedItems.first, item != previewColumn.item else { return }
        if item.url == previewColumn.item.url { previewColumn.update(item) } else { refreshFollowers() }
    }

    func applySort() {
        columns.forEach { $0.sort = (sortKey, sortAscending) }
    }

    func notifyPathIfChanged() {
        guard let path = columnPath else { return }
        if let reportedPath, ColumnChain.isSame(reportedPath, path) { return }
        reportedPath = path
        onColumnPathChange?(path)
    }

    private func open(_ item: FileItem) {
        let commandHeld = NSApp.currentEvent?.modifierFlags.contains(.command) == true
        if commandHeld, let onOpenInNewTab {
            onOpenInNewTab([item])
        } else {
            onOpen?([item])
        }
    }

    var isFocusInside: Bool { view.containsFirstResponder }

    // MARK: - 키보드

    private func handle(_ command: ColumnKeyCommand, in column: BrowserColumn) -> Bool {
        guard let index = columns.firstIndex(where: { $0 === column }) else { return false }
        switch command {
        case .open:
            let items = column.selectedItems
            if !items.isEmpty { onOpen?(items) }
        case .preview: previewService.toggle()
        case .back: onBack?()
        case .cancel: return onCancel?() ?? false
        case .left: moveLeft(from: index)
        case .right: moveRight(from: index)
        }
        return true
    }

    /// ←: 이 컬럼의 선택을 풀고(오른쪽 컬럼이 사라진다) 앞 컬럼으로 간다. 앞 컬럼의 폴더 선택은 남는다.
    private func moveLeft(from index: Int) {
        guard index > 0 else { return }
        columns[index].deselectAll(notify: true)
        activate(index - 1)
        view.window?.makeFirstResponder(columns[index - 1].tableView)
        reveal(columns[index - 1].view.frame)
    }

    /// →: 고른 폴더의 컬럼으로 들어가 첫 항목을 고른다. 코드로 골라 아직 열리지 않은 폴더면 연다.
    private func moveRight(from index: Int) {
        let selection = columns[index].selectedItems
        guard selection.count == 1, let folder = selection.first, folder.isBrowsable else { return }
        if index + 1 >= columns.count || !ColumnChain.isSame(columns[index + 1].directory, folder.url) {
            columnSelectionDidChange(columns[index])
        }
        guard columns.indices.contains(index + 1) else { return }
        let next = columns[index + 1]
        activate(index + 1)
        view.window?.makeFirstResponder(next.tableView)
        next.selectFirstIfEmpty()
        reveal(next.view.frame)
    }

    /// Quick Look이 떠 있을 때 위/아래 화살표로 지금 컬럼의 선택을 옮긴다.
    func forwardPreviewKey(_ event: NSEvent) -> Bool {
        let upDownKeyCodes: Set<UInt16> = [125, 126]
        guard upDownKeyCodes.contains(event.keyCode), columns.indices.contains(activeIndex) else { return false }
        columns[activeIndex].tableView.keyDown(with: event)
        return true
    }
}
