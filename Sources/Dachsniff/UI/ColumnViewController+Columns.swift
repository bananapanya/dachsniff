import AppKit
import DachsniffCore

// MARK: - 컬럼 줄 관리, 선택에 따른 갱신, 키보드, 너비 조절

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
            self.activeIndex = index
        }
        column.onLoad = { [weak self] column, selectionChanged in
            guard let self, self.columns.contains(where: { $0 === column }) else { return }
            column.filterBar?.refresh()
            if let error = column.loadError {
                self.onLoadError?(column.directory, error)
            }
            defer { self.onColumnLoad?(column.directory) }
            if column.autoSizesWidth {
                column.autoSizesWidth = false
                self.autoSize(column)
            }
            if selectionChanged {
                self.columnSelectionDidChange(column)
            } else if column === self.columns.last {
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

    var isFocusInside: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: view)
    }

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
        activeIndex = index - 1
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
        activeIndex = index + 1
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

    // MARK: - 배치와 너비

    func layoutColumns() {
        let clip = scrollView.contentView.bounds
        var x: CGFloat = 0
        for column in columns {
            column.view.frame = NSRect(x: x, y: 0, width: column.width, height: clip.height)
            x += column.width
        }
        if let previewColumn {
            previewColumn.frame = NSRect(x: x, y: 0, width: ColumnPreviewView.defaultWidth, height: clip.height)
            x += ColumnPreviewView.defaultWidth
        }
        strip.frame = NSRect(x: 0, y: 0, width: max(x, clip.width), height: clip.height)
    }

    /// 맨 오른쪽(미리보기 또는 마지막 컬럼)이 보이게 가로로 스크롤한다.
    func revealLastColumn() {
        guard let frame = previewColumn?.frame ?? columns.last?.view.frame else { return }
        reveal(frame)
    }

    private func reveal(_ frame: NSRect) {
        strip.scrollToVisible(frame)
    }

    private func resize(index: Int, from startWidths: [CGFloat], by delta: CGFloat, allColumns: Bool) {
        if allColumns {
            for (offset, column) in columns.enumerated() where startWidths.indices.contains(offset) {
                column.width = Self.clampedWidth(startWidths[offset] + delta)
                column.autoSizesWidth = false
            }
            defaultColumnWidth = Self.clampedWidth(startWidths[index] + delta)
        } else {
            columns[index].width = Self.clampedWidth(startWidths[index] + delta)
            columns[index].autoSizesWidth = false
        }
        layoutColumns()
    }

    /// 가장 긴 이름이 잘리지 않는 너비로 맞춘다.
    private func fitWidth(of column: BrowserColumn) {
        column.autoSizesWidth = false
        column.width = Self.clampedWidth(neededWidth(of: column, sampleLimit: .max))
        layoutColumns()
    }

    /// 처음 읽은 컬럼의 너비를 내용에 맞춘다(`ColumnAutoWidth`). 기본 너비보다 좁히지는 않는다.
    private func autoSize(_ column: BrowserColumn) {
        guard column.loadError == nil, !column.items.isEmpty else { return }
        let others = columns.lazy.filter { $0 !== column }.map(\.width).reduce(0, +)
        let preview = previewColumn == nil ? 0 : ColumnPreviewView.defaultWidth
        let room = scrollView.contentView.bounds.width - others - preview
        let width = ColumnAutoWidth.width(needed: neededWidth(of: column, sampleLimit: 5000),
                                          base: defaultColumnWidth, room: room,
                                          minimumWidth: Self.minColumnWidth, maximumWidth: Self.maxColumnWidth)
        guard abs(width - column.width) > 0.5 else { return }
        column.width = width
        layoutColumns()
        if column === columns.last { revealLastColumn() }
    }

    /// 가장 긴 이름(앞에서 `sampleLimit`개까지)이 잘리지 않는 컬럼 너비.
    private func neededWidth(of column: BrowserColumn, sampleLimit: Int) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: column.font]
        let widest = column.items.prefix(sampleLimit).lazy
            .map { ($0.name as NSString).size(withAttributes: attributes).width }.max() ?? 0
        // 테이블 inset 스타일의 좌우 여백, 세로 스크롤 막대, 손잡이 자리.
        let extra = ColumnCellView.chromeWidth + 20 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)
        return ceil(widest) + extra + ColumnResizeHandle.width
    }

    static func clampedWidth(_ width: CGFloat) -> CGFloat {
        min(max(width, minColumnWidth), maxColumnWidth)
    }
}
