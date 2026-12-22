import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 폴더를 읽는 동안 생긴 일(파일 변경, 사용자의 선택, 이름 편집)이 사라지거나 뒤집히지 않는다.
extension BrowsingUITests {
    @Test func watchesTheFolderFromTheStartOfLoading() async throws {
        let first = try temporaryFolder(["a.txt"]), second = try temporaryFolder(["b.txt"])
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (browser, window) = await browser(first)
        defer { window.close() }
        browser.navigate(to: second)
        #expect(browser.isLoadingFolder)
        #expect(browser.watcher.watchedPaths == [second.path])
    }

    @Test func changeDuringLoadIsAppliedAfterwards() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.loadFolder()
        let generation = browser.loadGeneration
        browser.folderDidChange(folder, .init(changedNames: ["a.txt"]))
        browser.folderDidChange(folder, .init(changedNames: ["b.txt"]))
        #expect(browser.changeWhileLoading?.changedNames == ["a.txt", "b.txt"])
        try Data().write(to: folder.appendingPathComponent("b.txt"))
        await wait { !browser.isLoadingFolder && browser.activeView.itemCount == 2 }
        #expect(browser.activeView.items.map(\.name).sorted() == ["a.txt", "b.txt"])
        #expect(browser.changeWhileLoading == nil)
        #expect(browser.loadGeneration == generation, "몇 개만 바뀌었으면 폴더를 다시 읽지 않는다")
    }

    /// 그 폴더를 펼쳐 둔 앞 목록이 아직 화면에 있어도, 변경은 읽고 있는 목록의 것이다.
    @Test func changeWhileEnteringAnExpandedFolderIsApplied() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let sub = folder.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data().write(to: sub.appendingPathComponent("a.txt"))
        let (browser, window) = await browser(folder)
        defer { window.close() }
        let list = try #require(browser.activeView as? FileListViewController)
        list.toggleTree(try #require(list.items.first))
        await wait { list.items.count == 2 }

        browser.navigate(to: sub)
        browser.folderDidChange(sub, .init(changedNames: ["b.txt"]))

        #expect(browser.isLoadingFolder)
        #expect(browser.changeWhileLoading?.changedNames == ["b.txt"])
        await wait { browser.hasCurrentListing && !browser.isLoadingFolder }
        #expect(list.items.map(\.name) == ["a.txt"])
    }

    @Test func unreadableFolderRecoversWithItsWholeListing() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        let gone = folder.appendingPathComponent("gone", isDirectory: true)
        browser.navigate(to: gone)
        await wait { browser.folderError != nil }
        try FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        for name in ["1", "2", "3"] { try Data().write(to: gone.appendingPathComponent(name)) }
        browser.folderDidChange(gone, .init(changedNames: ["1"]))
        await wait { browser.activeView.itemCount == 3 }
        #expect(browser.activeView.itemCount == 3)
        #expect(browser.folderError == nil)
    }

    @Test func slowFolderDoesNotKeepShowingThePreviousOne() async throws {
        let small = try temporaryFolder(["a.txt"]), big = try temporaryFolder((0..<3_000).map { "f\($0)" })
        defer { [small, big].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (browser, window) = await browser(small)
        defer { window.close() }
        browser.activeView.select([small.appendingPathComponent("a.txt")])
        let limit = BrowserViewController.staleListLimit
        BrowserViewController.staleListLimit = 0
        defer { BrowserViewController.staleListLimit = limit }
        browser.navigate(to: big)
        let end = Date().addingTimeInterval(3)
        while browser.shownFolder?.url.path == small.path, Date() < end { await Task.yield() }
        #expect(browser.shownFolder == nil)
        #expect(browser.activeView.itemCount == 0)
        #expect(browser.itemTargets.isEmpty)
        #expect(browser.interactions.folderURL?.path == big.path)
        #expect(browser.statusLabel.stringValue == "읽는 중…")
        await wait { browser.activeView.itemCount == 3_000 }
        #expect(browser.activeView.itemCount == 3_000)
    }

    @Test(arguments: [false, true]) func lateItemIsSelectedOnlyIfNothingElseWas(userSelects: Bool) async throws {
        let folder = try temporaryFolder(["a.txt", "b.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        let late = folder.appendingPathComponent("late.txt")
        browser.showCurrentDirectory(selecting: late)
        await wait { !browser.isLoadingFolder }
        if userSelects { browser.activeView.select([folder.appendingPathComponent("a.txt")]) }
        try Data().write(to: late)
        browser.folderDidChange(folder, .init(changedNames: ["late.txt"]))
        await wait { browser.activeView.itemCount == 3 }
        #expect(browser.activeView.selectedItems.map(\.name) == [userSelects ? "a.txt" : "late.txt"])
        #expect(browser.pendingSelection == nil)
    }

    @Test(arguments: [("new.txt", "new.txt"), ("a.md", nil), ("a/b.txt", nil)] as [(String, String?)])
    func leavingTheFolderEndsTheRename(typed: String, committed: String?) async throws {
        let folder = try temporaryFolder(["a.txt"]), other = try temporaryFolder(["b.txt"])
        defer { [folder, other].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        let list = try #require(browser.activeView as? FileListViewController)
        var renamed: [String] = []
        browser.interactions.onRename = { renamed.append($1) }
        #expect(list.beginRenaming(folder.appendingPathComponent("a.txt")))
        browser.interactions.renameController.activeField?.stringValue = typed
        browser.navigate(to: other)
        #expect(!browser.interactions.isRenaming)
        #expect(renamed == [committed].compactMap { $0 })
        #expect(window.attachedSheet == nil)
        await wait { browser.activeView.items.map(\.name) == ["b.txt"] }
        #expect(browser.activeView.items.map(\.name) == ["b.txt"])
    }

    @Test func finishedOperationLeavesTheFilterBeingTyped() async throws {
        let folder = try temporaryFolder(["a.txt", "b.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.filterCurrentFolder(nil)
        let bar = try #require(browser.folderFilter)
        #expect(bar.containsFirstResponder)
        var finished = false
        browser.perform(.newFolder(in: folder, name: "made")) { _ in finished = true }
        await wait { finished && browser.activeView.itemCount == 3 }
        await pause(0.2)
        #expect(browser.folderFilter === bar)
        browser.closeFolderFilter()
        #expect(browser.isFocusInContent)
    }
}
