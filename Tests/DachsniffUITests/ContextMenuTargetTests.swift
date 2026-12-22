import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 우클릭 메뉴가 떠 있는 동안 폴더가 바뀌어도 액션은 누른 항목에 간다.
extension BrowsingUITests {
    @Test func listMenuKeepsItemWhenRowsShift() async {
        let list = FileListViewController(settings: .standard, interactions: nil)
        let window = window(list)
        defer { window.close() }
        list.show(items(["b", "c", "d"]), keepingState: false)
        list.select([items(["b"])[0].url])
        window.layoutIfNeeded()
        openMenu(on: list.tableView, row: 1)
        #expect(list.actionItems.map(\.name) == ["c"])
        list.show(items(["a", "b", "c", "d"]), keepingState: true)
        #expect(list.actionItems.map(\.name) == ["c"])
        await pause(0.05)
        #expect(list.actionItems.map(\.name) == ["c"])
        // 누른 항목이 없어져도 선택해 둔 다른 파일로 넘어가지 않는다.
        list.show(items(["a", "b", "d"]), keepingState: true)
        #expect(list.actionItems.map(\.name) == ["c"])
        list.tableView.didCloseMenu(NSMenu(), with: nil)
        #expect(list.actionItems.map(\.name) == ["c"])
        await pause(0.05)
        #expect(list.actionItems.map(\.name) == ["b"])
    }

    @Test func iconMenuKeepsItemWhenItemsShift() {
        let icons = IconViewController(settings: .standard, interactions: nil)
        let window = window(icons)
        defer { window.close() }
        icons.show(items(["b", "c", "d"]), keepingState: false)
        window.layoutIfNeeded()
        icons.collectionView.layoutSubtreeIfNeeded()
        icons.collectionView.menu = NSMenu()
        let frame = icons.collectionView.layoutAttributesForItem(at: IndexPath(item: 1, section: 0))!.frame
        _ = icons.collectionView.menu(for: rightClick(icons.collectionView, NSPoint(x: frame.midX, y: frame.midY)))
        #expect(icons.actionItems.map(\.name) == ["c"])
        icons.show(items(["a", "b", "c", "d"]), keepingState: true)
        #expect(icons.actionItems.map(\.name) == ["c"])
    }

    @Test func columnMenuKeepsItemWhenColumnReloads() async throws {
        let columns = ColumnViewController(loader: { [items] _, _, _ in items(["b", "c", "d"]) })
        let window = window(columns)
        defer { window.close() }
        columns.showPath(URL(fileURLWithPath: "/tmp/dachsniff-ui", isDirectory: true), root: URL(fileURLWithPath: "/tmp/dachsniff-ui", isDirectory: true))
        let column = try #require(columns.columns.last)
        await wait { column.items.count == 3 }
        column.select([items(["b"])[0].url], notify: false)
        window.layoutIfNeeded()
        openMenu(on: column.tableView, row: 1)
        #expect(columns.actionItems.map(\.name) == ["c"])
        column.setItems(items(["a", "b", "c", "d"]))
        #expect(columns.actionItems.map(\.name) == ["c"])
        columns.removeColumns(after: -1)
        #expect(columns.actionItems.map(\.name) == ["c"])
    }

    @Test func menuOnSelectionActsOnWholeSelection() {
        let list = FileListViewController(settings: .standard, interactions: nil)
        let window = window(list)
        defer { window.close() }
        list.show(items(["a", "b", "c"]), keepingState: false)
        list.select(items(["a", "b"]).map(\.url))
        window.layoutIfNeeded()
        openMenu(on: list.tableView, row: 1)
        #expect(list.actionItems.map(\.name) == ["a", "b"])
        #expect(list.actionItemCount == 2)
    }

    @Test func targetSurvivesReopeningButNotAnUnopenedMenu() async {
        let target = ContextMenuTarget()
        let pair = items(["a", "b"])
        target.begin(pair[0])
        target.menuWillOpen()
        target.menuDidClose()
        target.begin(pair[1])
        target.menuWillOpen()
        await pause(0.05)
        #expect(target.item?.name == "b")
        target.menuDidClose()
        target.begin(pair[0])
        await pause(0.05)
        #expect(target.item == nil)
    }
}
