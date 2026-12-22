import AppKit
import DachsniffCore

// MARK: - 칸과의 연결 (PaneContentView)
//
// 칸이 보는 "항목"은 가장 깊은 폴더 컬럼의 항목이다. 선택·이름 변경은 항목이 든 컬럼에서 한다.

extension ColumnViewController {
    /// 가장 깊은 폴더 컬럼의 항목, 표시 순서대로.
    var items: [FileItem] { columns.last?.items ?? [] }

    /// 가장 깊은 폴더 컬럼의 항목을 바꾼다(칸이 그 폴더를 다시 읽었을 때). 선택과 스크롤은 그대로 두고,
    /// 바뀐 것이 없으면 다시 그리지 않는다. 컬럼은 스스로 폴더를 읽으므로 `keepingState`와 관계없이 같다.
    func show(_ items: [FileItem], keepingState: Bool) {
        columns.last?.setItems(items)
    }

    /// 항목들이 든 컬럼(첫 항목의 상위 폴더)에서 고른다. 폴더를 골라도 다음 컬럼을 열지 않는다.
    /// 파일 하나면 미리보기 컬럼은 보여 준다. 그 컬럼이 더 깊은 컬럼 앞에 있으면 뒤 컬럼이 닫혀 현재 폴더가 바뀌고,
    /// 그때는 `onColumnPathChange`로 알린다. 그 컬럼에 항목이 아직 없으면(읽기 전) 아무것도 바꾸지 않고 false.
    @discardableResult
    func select(_ urls: [URL]) -> Bool {
        guard let first = urls.first else { return false }
        let parent = BrowserColumn.key(first.deletingLastPathComponent())
        guard let index = columns.firstIndex(where: { BrowserColumn.key($0.directory) == parent }) else { return false }
        let column = columns[index]
        guard column.isLoaded else { return false }
        let rows = column.matchingRows(urls)
        guard !rows.isEmpty else { return false }
        select(in: index, rows: rows, scroll: true)
        return true
    }

    func select(in index: Int, rows: IndexSet, scroll: Bool) {
        if index < columns.count - 1 { onBeforeColumnChange?() }
        let column = columns[index]
        removeColumns(after: index)
        column.select(rows: rows, notify: false, scroll: scroll)
        if case .preview(let item) = ColumnFollower(selection: column.selectedItems), showsPreviewColumn {
            addPreview(item)
        }
        activeIndex = index
        layoutColumns()
        revealLastColumn()
        notifyPathIfChanged()
        previewService.refresh()
        onSelectionChange?()
    }

    /// 그 폴더의 컬럼만 다시 읽는다. 선택은 URL로 유지한다.
    func reloadColumn(_ directory: URL) {
        let key = BrowserColumn.key(directory)
        for column in columns where BrowserColumn.key(column.directory) == key {
            column.refresh(using: loader, includeHidden: showsHiddenFiles)
        }
    }

    /// 잘라낸 항목 표시가 바뀌었을 때 컬럼을 다시 그린다(선택은 그대로).
    func refreshCutState() {
        columns.forEach { $0.refreshCutState() }
    }

    func refreshDecorations(_ keys: Set<String>) {
        columns.forEach { $0.refreshDecorations(keys) }
        if let previewColumn, keys.contains(ItemListDiff.key(for: previewColumn.item.url)) {
            previewColumn.refreshIcon()
        }
    }

    // MARK: - 이름 변경

    /// 항목이 든 컬럼에서 그 행을 골라 이름 편집을 시작한다. 보이는 컬럼에 없으면 false.
    @discardableResult
    func beginRenaming(_ url: URL) -> Bool {
        guard !interactions.isRenaming else { return false }
        let parent = BrowserColumn.key(url.deletingLastPathComponent())
        guard let column = columns.first(where: { BrowserColumn.key($0.directory) == parent }),
              let row = column.row(for: url), let item = column.item(at: row) else { return false }
        if column.selectedItems.map(\.url) != [item.url] {
            select([url])
        }
        guard let field = cellView(for: url)?.textField else { return false }
        return interactions.beginRenaming(
            item, in: field,
            provider: { [weak self] item in self?.cellView(for: item.url)?.textField },
            onEnd: { [weak self] in self?.renamingDidEnd() })
    }

    private func renamingDidEnd() {
        columns.forEach { $0.applyDeferred() }
        columns.last?.filterBar?.resumeAfterRename()
        if !isFocusInside { focus() }
    }
}
