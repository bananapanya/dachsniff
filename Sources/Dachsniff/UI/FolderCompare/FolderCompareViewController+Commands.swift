import AppKit
import DachsniffCore
import Quartz

// MARK: - 메뉴와 키 입력
//
// 선택자 이름은 탐색 화면(`BrowserViewController`)의 것과 같게 지어 메인 메뉴의 명령과 단축키를 그대로 받는다.

extension FolderCompareViewController: NSMenuItemValidation {
    @objc func undo(_ sender: Any?) { fileOperations.undo(window: view.window) }
    @objc func redo(_ sender: Any?) { fileOperations.redo(window: view.window) }
    /// ⌘R.
    @objc func reloadDirectory(_ sender: Any?) { compare() }
    @objc func togglePreview(_ sender: Any?) { previewService.toggle() }
    @objc func copyPath(_ sender: Any?) { copyPaths(of: results.selectedRows) }
    @objc func getInfo(_ sender: Any?) { InfoWindowPresenter.shared.show(for: urls(of: results.selectedRows)) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)):
            menuItem.title = fileOperations.undoMenuTitle
            return fileOperations.canUndo
        case #selector(redo(_:)):
            menuItem.title = fileOperations.redoMenuTitle
            return fileOperations.canRedo
        case #selector(reloadDirectory(_:)):
            return canCompare && !session.isRunning
        case #selector(togglePreview(_:)), #selector(copyPath(_:)), #selector(getInfo(_:)):
            return results.tableView.numberOfSelectedRows > 0
        default:
            return true
        }
    }

    // MARK: - 대상

    /// 항목이 있는 자리. 양쪽에 다 있으면 둘 다(왼쪽 먼저).
    private func urls(of rows: [FolderCompareRow]) -> [URL] {
        guard let comparison = session.comparison else { return [] }
        return rows.flatMap { row in
            FolderCompareSide.allCases.filter { row.items[$0] != nil }.map { comparison.url(of: row, on: $0) }
        }
    }

    var previewURLs: [URL] { urls(of: results.selectedRows) }

    private func copyPaths(of rows: [FolderCompareRow]) {
        let paths = urls(of: rows).map(\.path)
        guard !paths.isEmpty else { return }
        let pasteboard = fileOperations.pasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
    }

    /// 탐색 창에서 보여 준다. `side`가 없거나 그쪽에 항목이 없으면 있는 쪽(둘 다 있으면 왼쪽)을 보여 준다.
    func reveal(_ row: FolderCompareRow, on side: FolderCompareSide? = nil) {
        guard let comparison = session.comparison else { return }
        let present = FolderCompareSide.allCases.filter { row.items[$0] != nil }
        guard let shown = side.flatMap({ present.contains($0) ? $0 : nil }) ?? present.first else { return }
        onReveal?(comparison.url(of: row, on: shown), comparison.roots[shown])
    }

    // MARK: - 키 입력

    func handleTableKey(_ event: NSEvent) -> Bool {
        if event.charactersIgnoringModifiers == "/",
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            findInPane(nil)
            return true
        }
        guard let command = FileListKeyCommand(event: event) else { return false }
        switch command {
        case .open:
            guard let row = results.selectedRows.first else { return false }
            reveal(row)
        case .preview:
            guard !results.selectedRows.isEmpty else { return false }
            previewService.toggle()
        case .back, .cancel:
            return false
        }
        return true
    }

    /// 훑어보기가 떠 있을 때 ↑/↓로 줄을 옮겨 가며 본다.
    func handlePreviewKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 125 || event.keyCode == 126 else { return false }
        results.tableView.keyDown(with: event)
        return true
    }

    // MARK: - 문맥 메뉴

    func contextMenuItems(for rows: [FolderCompareRow]) -> [NSMenuItem] {
        func item(_ title: String, enabled: Bool = true, _ action: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            // 대상이 없는 항목은 꺼진 채로 둔다(메뉴가 자동으로 켜지 않게 액션을 붙이지 않는다).
            if enabled { MenuItemClosureTarget.attach(to: item, handler: action) }
            return item
        }
        var items = FolderCompareSide.allCases.reversed().map { side -> NSMenuItem in
            let count = candidates(to: side, from: rows).count
            return item(FolderCompareText.copyButton(to: side, count: count), enabled: count > 0) { [weak self] in
                self?.copy(rows, to: side)
            }
        }
        items.append(.separator())
        for side in FolderCompareSide.allCases {
            let row = rows.count == 1 && rows[0].items[side] != nil ? rows[0] : nil
            items.append(item("\(FolderCompareText.name(of: side)) 항목 보기", enabled: row != nil) { [weak self] in
                if let row { self?.reveal(row, on: side) }
            })
        }
        items.append(.separator())
        items.append(item("정보 가져오기") { [weak self] in
            if let self { InfoWindowPresenter.shared.show(for: self.urls(of: rows)) }
        })
        items.append(item("경로 복사") { [weak self] in self?.copyPaths(of: rows) })
        return items
    }
}
