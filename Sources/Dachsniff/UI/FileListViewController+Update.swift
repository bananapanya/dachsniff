import AppKit
import DachsniffCore

// MARK: - 목록 갱신과 보기 설정
//
// - 새 폴더: 선택을 비우고 맨 위로.
// - 같은 폴더를 다시 읽음(⌘R, 작업 뒤, 실시간 갱신): 바뀐 것이 없으면 아무것도 하지 않는다. 항목이 생기거나
//   사라지기만 했으면 그 행만 지우고 끼운다(선택·스크롤이 그대로). 순서가 바뀌었으면 다시 그리되 선택과 스크롤을 지킨다.
// - 이름을 고치는 중이면 끝날 때까지 미룬다.

extension FileListViewController {
    func show(_ newItems: [FileItem], keepingState: Bool) {
        if !keepingState { cancelSizeRequest() }
        defer { cancelStaleSizeRequest() }
        if interactions.isRenaming {
            deferredShow = (newItems, keepingState || deferredShow?.keepingState == true)
            return
        }
        if let filterBar {
            sourceItems = newItems
            filterBar.refresh(restarting: !keepingState)
            if filterBar.matches != nil { return }
            redrawFilter()
            return
        }
        guard keepingState else {
            expandedContents.removeAll()
            expandedSizePaths.removeAll()
            childRequests.values.forEach { $0.cancel() }
            childRequests.removeAll()
            changedWhileLoading.removeAll()
            restorationAttempts.removeAll()
            deferredTreeRefresh = false
            sourceItems = newItems
            rows = makeRows(newItems)
            tableView.reloadData()
            tableView.deselectAll(nil)
            if rows.count > 0 { tableView.scrollRowToVisible(0) }
            previewService.refresh()
            return
        }
        let diff = ItemListDiff.between(sourceItems, newItems)
        guard !diff.isEmpty else {
            refreshCounts.unchanged += 1
            return
        }
        sourceItems = newItems
        let newRows = makeRows(newItems, reusing: rows)
        pruneTree(using: newRows)
        if let changes = RowChanges.between(old: rows.rowKeys, new: newRows.rowKeys) {
            refreshCounts.rowUpdates += 1
            applyRowChanges(changes, newRows: newRows, updated: diff.updated)
        } else {
            refreshCounts.reloads += 1
            reloadKeepingState(newRows)
        }
        previewService.refresh()
    }

    /// 설정을 적용한다. 정렬·그룹이 바뀌면 선택을 유지한 채 다시 배치한다. `onViewSettingsChange`는 부르지 않는다.
    func apply(_ settings: ViewSettings) {
        let old = viewSettings
        guard settings != old else { return }
        viewSettings = settings
        guard isViewLoaded else { return }
        if old.listColumns != settings.listColumns || old.sortKey != settings.sortKey || old.sortAscending != settings.sortAscending {
            columns.apply(settings.listColumns, sort: (settings.sortKey, settings.sortAscending))
        }
        if old.textSize != settings.textSize {
            tableView.rowHeight = Self.rowHeight(forTextSize: settings.textSize)
        }
        if old.sortKey != settings.sortKey || old.sortAscending != settings.sortAscending || old.grouping != settings.grouping {
            rearrange()
        } else if old.textSize != settings.textSize {
            tableView.reloadData()
        }
    }

    /// 헤더에서 바꾼 컬럼 구성. 정렬이 바뀌었으면 보기 설정의 정렬도 바꾸고 바로 다시 정렬한다.
    func userChangedLayout(_ layout: ColumnLayout) {
        let old = viewSettings.listColumns
        viewSettings.listColumns = layout
        if old.sortKey != layout.sortKey || old.sortAscending != layout.sortAscending {
            viewSettings.setSort(layout.sortKey, ascending: layout.sortAscending)
            rearrange()
            layoutReport.cancel()
            onViewSettingsChange?(viewSettings)
            return
        }
        layoutReport.schedule { [weak self] in
            guard let self else { return }
            self.onViewSettingsChange?(self.viewSettings)
        }
    }

    func makeRows(_ items: [FileItem], reusing previous: SectionedRows = SectionedRows()) -> SectionedRows {
        SectionedRows(sections: filterBar?.orderedSections ?? ItemGrouper.sections(
            for: filterBar?.matches ?? items, grouping: viewSettings.grouping,
            sortKey: viewSettings.sortKey, ascending: viewSettings.sortAscending), reusing: previous) { folder in
                guard filterBar?.matches == nil, !showsItemLocations, let nested = expandedContents[folder.url] else { return [] }
                return FileItemSorter.sorted(nested, by: viewSettings.sortKey, ascending: viewSettings.sortAscending)
            }
    }

    // MARK: - 내부

    /// 정렬·그룹이 바뀌었을 때. 원본도 보이는 순서로 맞춰 두어, 이어지는 갱신은 정렬된 목록을 확인만 하게 한다.
    private func rearrange() {
        filterBar?.invalidateOrder()
        reloadKeepingState(makeRows(sourceItems))
        guard filterBar?.matches == nil, !showsItemLocations else { return }
        let ordered = rows.topLevelItems
        if ordered.count == sourceItems.count { sourceItems = ordered }
    }

    private func applyRowChanges(_ changes: RowChanges.Result, newRows: SectionedRows, updated: [FileItem]) {
        rows = newRows
        if !changes.removed.isEmpty || !changes.inserted.isEmpty {
            tableView.beginUpdates()
            tableView.removeRows(at: changes.removed, withAnimation: [])
            tableView.insertRows(at: changes.inserted, withAnimation: [])
            tableView.endUpdates()
        }
        // 속성이 바뀐 항목과 구간 머리글(개수)을 다시 그린다.
        var refresh = IndexSet(updated.compactMap { newRows.row(of: $0.url) })
        for index in 0..<newRows.count where newRows.header(at: index) != nil {
            refresh.insert(index)
        }
        if !refresh.isEmpty {
            tableView.reloadData(forRowIndexes: refresh, columnIndexes: IndexSet(integersIn: 0..<tableView.numberOfColumns))
        }
    }

    /// 다시 그리되 선택(URL로)과 스크롤 위치를 지킨다.
    func reloadKeepingState(_ newRows: SectionedRows) {
        let selected = selectedItems.map(\.url)
        let scrollOrigin = tableView.enclosingScrollView?.contentView.bounds.origin
        rows = newRows
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(selected.compactMap(row(of:))), byExtendingSelection: false)
        if let scrollOrigin { tableView.scroll(scrollOrigin) }
    }
}
