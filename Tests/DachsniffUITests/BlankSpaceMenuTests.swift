import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 빈 곳에서 연 문맥 메뉴는 골라 둔 항목이 아니라 그 폴더에 한다(Finder와 같다).
extension BrowsingUITests {
    @Test func blankSpaceMenuClearsTheSelection() {
        let list = FileListViewController(settings: .standard, interactions: nil)
        let icons = IconViewController(settings: ViewSettings(mode: .icon), interactions: nil)
        let gallery = GalleryViewController(settings: ViewSettings(mode: .gallery), interactions: nil)
        let views: [(NSViewController & PaneContentView, NSView)] = [
            (list, list.tableView), (icons, icons.collectionView), (gallery, gallery.collectionView),
        ]
        for (controller, view) in views {
            let window = window(controller)
            defer { window.close() }
            controller.show(items(["a", "b"]), keepingState: false)
            window.layoutIfNeeded()
            controller.select(items(["a", "b"]).map(\.url))
            var changes = 0
            controller.onSelectionChange = { changes += 1 }
            let blank = rightClick(view, NSPoint(x: view.visibleRect.maxX - 20, y: view.visibleRect.maxY - 20))
            // 메뉴가 없으면 아무 일도 없다.
            view.menu = nil
            _ = view.menu(for: blank)
            #expect(controller.actionItemCount == 2)
            view.menu = NSMenu()
            _ = view.menu(for: blank)
            #expect(controller.selectedItems.isEmpty && controller.actionItems.isEmpty && controller.actionItemCount == 0)
            #expect(changes == 1)
        }
    }

    @Test func blankSpaceMenuInColumnsActsOnThatColumn() async throws {
        let root = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: root) }
        let sub = root.appendingPathComponent("Sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        try Data().write(to: sub.appendingPathComponent("a.txt"))
        let columns = ColumnViewController()
        let window = window(columns)
        defer { window.close() }
        columns.showPath(sub, root: root)
        await wait { columns.columns.count == 2 && columns.columns.allSatisfy { $0.items.count == 1 } }
        try #require(columns.columns.count == 2)
        let tables = columns.columns.map(\.tableView)
        tables.forEach { $0.menu = NSMenu() }
        window.layoutIfNeeded()
        window.makeFirstResponder(tables[0])
        #expect(columns.selectedItems.map(\.name) == ["Sub"])
        func rightClickBlank(_ table: NSTableView) {
            _ = table.menu(for: rightClick(table, NSPoint(x: 40, y: table.visibleRect.maxY - 20)))
        }
        // 앞 컬럼에서 고른 폴더는 두 번째 컬럼 메뉴의 대상이 아니다. 컬럼은 그대로 열려 있다.
        rightClickBlank(tables[1])
        #expect(columns.actionItems.isEmpty && columns.actionItemCount == 0)
        #expect(columns.columnPath?.lastPathComponent == "Sub")
        // 첫 컬럼의 빈 곳은 첫 폴더가 대상이다. 뒤 컬럼은 닫힌다.
        rightClickBlank(tables[0])
        #expect(columns.actionItems.isEmpty && columns.columns.count == 1)
    }
}
