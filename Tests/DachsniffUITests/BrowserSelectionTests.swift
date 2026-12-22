import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 늦게 끝난 작업이나 다시 읽기가 그 사이 사용자가 고른 것을 되돌리지 않는다.
extension BrowsingUITests {
    @Test func columnReloadKeepsSelectionMadeWhileLoading() async {
        let column = BrowserColumn(directory: URL(fileURLWithPath: "/tmp/dachsniff-ui", isDirectory: true), width: 200, sort: (.name, true))
        column.setItems(items(["a", "b", "c"]))
        column.select([items(["a"])[0].url], notify: false)
        let gate = DispatchSemaphore(value: 0)
        let loaded = items(["a", "b", "c", "new"])
        var changed: Bool?
        column.onLoad = { _, selectionChanged in changed = selectionChanged }
        column.load(using: { _, _, _ in gate.wait(); return loaded }, includeHidden: false)
        await pause(0.05)
        column.select(rows: IndexSet(integer: 2), notify: true)
        gate.signal()
        await wait { changed != nil }
        #expect(column.items.count == 4)
        #expect(column.selectedItems.map(\.name) == ["c"])
        #expect(changed == false)
    }

    @Test func finishedRenameKeepsNewerSelection() async throws {
        let folder = try temporaryFolder(["a.txt", "c.txt", "d.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.activeView.select([folder.appendingPathComponent("a.txt")])
        browser.perform(.rename(folder.appendingPathComponent("a.txt"), to: "b.txt"))
        browser.activeView.select([folder.appendingPathComponent("c.txt")])
        await wait { browser.activeView.items.contains { $0.name == "b.txt" } }
        await pause(0.5)
        #expect(browser.activeView.items.map(\.name).sorted() == ["b.txt", "c.txt", "d.txt"])
        #expect(browser.activeView.selectedItems.map(\.name) == ["c.txt"])
    }

    @Test func consecutiveOperationsSelectTheLastResult() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.activeView.select([folder.appendingPathComponent("a.txt")])
        // 가벼운 작업은 나란히 돌아 끝나는 순서가 정해져 있지 않다. 나중에 끝난 쪽이 선택돼야 한다.
        var finished: [String] = []
        for name in ["first", "second"] {
            browser.perform(.newFolder(in: folder, name: name)) { _ in finished.append(name) }
        }
        await wait { finished.count == 2 && browser.activeView.selectedItems.map(\.name) == [finished[1]] }
        await pause(0.3)
        #expect(finished.count == 2)
        #expect(browser.activeView.selectedItems.map(\.name) == finished.suffix(1))
    }

    @Test func failedRenameShowsOriginalName() async throws {
        let folder = try temporaryFolder(["a.txt", "c.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        let list = try #require(browser.activeView as? FileListViewController)
        browser.interactions.onRename = { _, _ in }
        let url = folder.appendingPathComponent("a.txt")
        #expect(list.beginRenaming(url))
        list.interactions.renameController.submit("b.txt")
        browser.reload()
        await pause(0.3)
        let item = try #require(list.items.first { $0.name == "a.txt" })
        browser.interactions.renameController.restoreName(of: item)
        let row = try #require(list.row(of: url))
        #expect(list.nameCell(atRow: row)?.textField?.stringValue == "a.txt")
    }

    @Test func unreadableFolderKeepsItsReason() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.navigate(to: folder.appendingPathComponent("gone", isDirectory: true))
        await wait { browser.folderError != nil }
        let reason = try #require(browser.folderError).localizedDescription
        browser.activeView.onSelectionChange?()
        #expect(browser.statusLabel.stringValue == reason)
        browser.navigate(to: folder)
        await wait { browser.activeView.itemCount == 1 }
        #expect(browser.folderError == nil)
        #expect(browser.statusLabel.stringValue != reason)
    }

    @Test func columnReportsWhyItCouldNotBeRead() async {
        var fails = true
        let columns = ColumnViewController(loader: { [items] _, _, _ in
            if fails { throw CocoaError(.fileReadNoPermission) }
            return items(["a"])
        })
        let folder = URL(fileURLWithPath: "/tmp/dachsniff-ui", isDirectory: true)
        columns.showPath(folder, root: folder)
        await wait { columns.folderError != nil }
        #expect(columns.folderError != nil)
        fails = false
        columns.reload()
        await wait { columns.folderError == nil }
        #expect(columns.folderError == nil)
    }
}
