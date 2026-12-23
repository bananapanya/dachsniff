import AppKit
import DachsniffCore

// MARK: - 폴더를 여는 명령, 문맥 메뉴, 키 입력
//
// 선택자 이름은 탐색 화면(`BrowserViewController`)의 것과 같게 지어 메인 메뉴의 명령과 단축키를 그대로 받는다.

extension FolderSizeChangesViewController: NSMenuItemValidation {
    typealias Row = FolderSizeChangeReport.Row

    /// ⌘R.
    @objc func reloadDirectory(_ sender: Any?) { onRefresh?() }
    @objc func copyPath(_ sender: Any?) { table.selectedRow.map(copyPath(of:)) }
    @objc func getInfo(_ sender: Any?) { table.selectedRow.map(showInfo) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copyPath(_:)): return table.selectedRow != nil
        case #selector(getInfo(_:)): return table.selectedRow.map(FolderSizeChangesTable.exists) == true
        default: return true
        }
    }

    /// 앱이나 보관함 같은 패키지는 안을 여는 대신 상위 폴더에서 고른다.
    func open(_ row: Row) {
        guard FolderSizeChangesTable.exists(row) else { return }
        (row.isPackage ? onReveal : onOpenFolder)?(FolderSizeChangesTable.url(row))
    }

    func reveal(_ row: Row) {
        if FolderSizeChangesTable.exists(row) { onReveal?(FolderSizeChangesTable.url(row)) }
    }

    private func copyPath(of row: Row) {
        let pasteboard = DebugSnapshot.isActive ? DebugSnapshot.pasteboard : .general
        pasteboard.clearContents()
        pasteboard.setString(row.path, forType: .string)
    }

    private func showInfo(_ row: Row) {
        InfoWindowPresenter.shared.show(for: [FolderSizeChangesTable.url(row)])
    }

    /// 지워진 폴더는 경로만 복사할 수 있다.
    func contextMenuItems(for row: Row) -> [NSMenuItem] {
        let exists = FolderSizeChangesTable.exists(row)
        func item(_ title: String, enabled: Bool = true, _ action: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            // 할 수 없는 항목은 꺼진 채로 둔다(메뉴가 자동으로 켜지 않게 액션을 붙이지 않는다).
            if enabled { MenuItemClosureTarget.attach(to: item, handler: action) }
            return item
        }
        var items = [item("상위 폴더에서 보기", enabled: exists) { [weak self] in self?.reveal(row) }]
        if !row.isPackage { items.insert(item("열기", enabled: exists) { [weak self] in self?.open(row) }, at: 0) }
        return items + [
            .separator(),
            item("정보 가져오기", enabled: exists) { [weak self] in self?.showInfo(row) },
            item("경로 복사") { [weak self] in self?.copyPath(of: row) },
        ]
    }

    /// Esc는 고른 폴더를 풀어 전체의 추이로 돌아간다.
    func handleTableKey(_ event: NSEvent) -> Bool {
        guard case .cancel = FileListKeyCommand(event: event), table.selectedRow != nil else { return false }
        table.tableView.deselectAll(nil)
        return true
    }
}
