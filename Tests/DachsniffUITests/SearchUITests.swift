import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

extension BrowsingUITests {
    private func pressReturn(in browser: BrowserViewController, _ window: NSWindow) throws {
        let editor = try #require(window.firstResponder as? NSTextView)
        _ = browser.search.bar.control(NSControl(), textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
    }

    @Test func returnKeepsSearchResultsAndMovesFocus() async throws {
        let folder = try temporaryFolder(["report.txt", "report2.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.findInPane(nil)
        browser.search.bar.criteria = .init(text: "report", scope: .currentFolder, includesContent: false)
        browser.search.bar.onChange?(browser.search.bar.criteria)
        browser.search.add(["report.txt", "report2.txt"].map(folder.appendingPathComponent)) { _ in }
        await wait { browser.activeView.itemCount == 2 }
        try pressReturn(in: browser, window)
        #expect(browser.activeView.itemCount == 2)
        #expect(browser.isFocusInContent)
    }

    @Test func returnBeforeResultsMovesFocusWhenTheyArrive() async throws {
        let folder = try temporaryFolder(["report.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.findInPane(nil)
        browser.search.bar.criteria = .init(text: "report", scope: .currentFolder, includesContent: false)
        try pressReturn(in: browser, window)
        #expect(!browser.isFocusInContent)
        browser.search.add([folder.appendingPathComponent("report.txt")]) { _ in }
        await wait { browser.isFocusInContent }
        #expect(browser.isFocusInContent)
        #expect(browser.activeView.selectedItems.map(\.name) == ["report.txt"])
    }

    /// 검색을 닫으면 검색하기 전에 보던 모습 그대로다.
    @Test func closingSearchRestoresTheListing() async throws {
        let folder = try temporaryFolder((100..<300).map { "file-\($0).txt" })
        defer { try? FileManager.default.removeItem(at: folder) }
        let sub = folder.appendingPathComponent("a-sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data().write(to: sub.appendingPathComponent("inner.txt"))
        let (browser, window) = await browser(folder)
        defer { window.close() }
        await wait { browser.activeView.itemCount == 201 }
        let list = try #require(browser.activeView as? FileListViewController)
        list.toggleTree(try #require(list.items.first { $0.name == "a-sub" }))
        await wait { list.items.count == 202 }
        list.select([folder.appendingPathComponent("file-250.txt")])
        list.tableView.scrollRowToVisible(try #require(list.row(of: folder.appendingPathComponent("file-250.txt"))))
        let origin = try #require(list.positionScrollView).contentView.bounds.origin
        #expect(origin.y > 0)

        browser.findInPane(nil)
        browser.search.bar.criteria = .init(text: "file", scope: .currentFolder, includesContent: false)
        browser.search.bar.onChange?(browser.search.bar.criteria)
        browser.search.add([folder.appendingPathComponent("file-100.txt")]) { _ in }
        await wait { browser.activeView.itemCount == 1 }
        browser.closeSearch()

        await wait { browser.activeView.itemCount == 202 && browser.pendingPosition == nil }
        #expect(browser.activeView.selectedItems.map(\.name) == ["file-250.txt"])
        #expect(list.items.contains { $0.name == "inner.txt" })
        #expect(list.positionScrollView?.contentView.bounds.origin == origin)
    }

    /// 사본이 선택되지 않으면 이어서 누른 ⌘⌫가 원본을 버린다.
    @Test func duplicatingASearchResultSelectsTheCopy() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.findInPane(nil)
        browser.search.bar.criteria = .init(text: "a", scope: .currentFolder, includesContent: false)
        browser.search.bar.onChange?(browser.search.bar.criteria)
        browser.search.add([folder.appendingPathComponent("a.txt")]) { _ in }
        await wait { browser.activeView.itemCount == 1 }
        browser.activeView.select([folder.appendingPathComponent("a.txt")])

        browser.duplicateSelectedItems(nil)

        await wait { browser.activeView.itemCount == 2 }
        #expect(browser.activeView.selectedItems.map(\.name) == ["a 복사본.txt"])
    }

    /// 결과가 선택되지 않으면 갤러리에서는 고른 적 없는 첫 항목이 ⌘⌫의 대상이 된다.
    @Test(arguments: [ViewMode.list, .icon, .gallery]) func revealingSeveralResultsSelectsThem(mode: ViewMode) async throws {
        let folder = try temporaryFolder(["b.txt", "c.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("a"), withIntermediateDirectories: true)
        let found = ["b.txt", "c.txt"].map { folder.appendingPathComponent($0) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.changeViewSettings { $0.mode = mode }
        browser.findInPane(nil)
        browser.search.bar.criteria = .init(text: "txt", scope: .currentFolder, includesContent: false)
        browser.search.bar.onChange?(browser.search.bar.criteria)
        browser.search.add(found) { _ in }
        await wait { browser.activeView.itemCount == 2 }
        browser.activeView.select(found)

        browser.revealInEnclosingFolder(nil)

        await wait { browser.activeView.itemCount == 3 && browser.pendingSelection == nil }
        #expect(browser.content.mode == mode)
        #expect(browser.activeView.selectedItems.map(\.name).sorted() == ["b.txt", "c.txt"])
    }

    @Test func pruneKeepsBrokenLinksAndDropsMissingFiles() async throws {
        let folder = try temporaryFolder(["gone.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = folder.appendingPathComponent("broken"), gone = folder.appendingPathComponent("gone.txt")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/nope/missing")
        let search = PaneSearchController()
        search.start(PaneSearchRequest(text: "x", scope: .folder(folder), includesContent: false, tag: nil), includeHidden: false)
        defer { search.stop() }
        search.add([link, gone]) { _ in }
        await wait { search.results.count == 2 }
        try FileManager.default.removeItem(at: gone)
        search.prune()
        await wait { search.results.count == 1 }
        #expect(search.results.items.map(\.name) == ["broken"])
    }

    @Test func quickSearchRefreshKeepsSelectionAndScroll() throws {
        let results = QuickSearchResultsView(frame: NSRect(x: 0, y: 0, width: 700, height: 300))
        results.show(hits(150), highlighting: "f")
        results.layoutSubtreeIfNeeded()
        results.tableView.selectRowIndexes(IndexSet(0...4), byExtendingSelection: false)
        results.tableView.scrollRowToVisible(120)
        let clip = try #require(results.tableView.enclosingScrollView?.contentView)
        let position = clip.bounds.minY
        #expect(position > 0)
        results.show(hits(151), highlighting: "f", keeping: Set(results.selectedHits.map(\.path)))
        #expect(results.selectedHits.count == 5)
        #expect(clip.bounds.minY == position)
        results.show(hits(20), highlighting: "f1")
        #expect(results.selectedHits.map(\.name) == ["f0"])
    }

    @Test func quickSearchReturnWaitsForTheTypedQuery() async throws {
        let folder = try temporaryFolder(["alpha.txt", "beta.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = SearchIndexService(roots: [folder.path])
        service.start()
        defer { service.stop() }
        await wait(10) { service.status.state == .ready }
        let quick = QuickSearchViewController(service: service)
        let window = window(quick)
        defer { window.close() }
        quick.setQuery("alpha")
        await wait { quick.results.selectedHit?.name == "alpha.txt" }
        quick.setQuery("beta")
        var opened: String?
        quick.afterCurrentSearch { opened = $0.results.selectedHit?.name }
        await wait { opened != nil }
        #expect(opened == "beta.txt")
    }

    @Test func quickSearchCommandReturnWaitsForTheTypedQuery() async throws {
        let folder = try temporaryFolder(["alpha.txt", "beta.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = await startedService(folder)
        defer { service.stop() }
        let quick = QuickSearchViewController(service: service)
        let window = window(quick)
        defer { window.close() }
        quick.setQuery("alpha")
        await wait { quick.results.selectedHit?.name == "alpha.txt" }
        quick.setQuery("beta")
        var revealed: [String] = []
        quick.onReveal = { revealed.append($0.lastPathComponent) }
        let commandReturn = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        #expect(quick.handleKeyEquivalent(commandReturn))
        await wait { !revealed.isEmpty }
        #expect(revealed == ["beta.txt"])
    }

    /// 색인하는 동안에는 알림이 쉬지 않고 온다. 그래도 결과가 따라와야 하고, 항목 수가 그대로인 변경도 보여야 한다.
    @Test func quickSearchFollowsAnIndexThatKeepsChanging() async throws {
        let folder = try temporaryFolder(["alpha-0.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = await startedService(folder)
        defer { service.stop() }
        let quick = QuickSearchViewController(service: service)
        let window = VisibleWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = quick
        defer { window.close() }
        quick.prepareForShow()
        quick.setQuery("alpha")
        await wait { quick.results.hits.count == 1 }

        let index = service.engine.index
        let root = try #require(index.lookup(path: SearchIndexService.canonicalPath(folder)))
        let first = try #require(index.lookup(path: SearchIndexService.canonicalPath(folder) + "/alpha-0.txt"))
        var added = 0
        await wait(5) {
            added += 1
            index.insert(name: "alpha-\(added).txt", under: root, isDirectory: false)
            service.engine.updateStatus { _ in }
            return quick.results.hits.count > 1
        }
        #expect(quick.results.hits.count > 1)

        index.rename(first, to: "alpha-renamed.txt")
        service.engine.updateStatus { _ in }
        await wait(5) { quick.results.hits.contains { $0.name == "alpha-renamed.txt" } }
        #expect(quick.results.hits.contains { $0.name == "alpha-renamed.txt" })
    }

    /// 끊긴 네트워크 폴더에서는 실제 경로를 묻는 것만으로도 멈춘다. 메인 스레드는 기다리지 않는다.
    @Test func paneSearchAsksTheIndexOnceTheRealPathIsKnown() async throws {
        let folder = try temporaryFolder(["report.txt"])
        let link = folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + "-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        defer { [link, folder].forEach { try? FileManager.default.removeItem(at: $0) } }
        let service = await startedService(folder)
        defer { service.stop() }
        let search = PaneSearchController()
        search.searchIndex = service
        search.start(PaneSearchRequest(text: "report", scope: .folder(link), includesContent: false, tag: nil), includeHidden: false)
        defer { search.stop() }

        #expect(search.scopePaths == [link.path])
        #expect(search.isSearching)
        await wait { search.results.count == 1 }
        #expect(search.results.items.map(\.name) == ["report.txt"])
        #expect(search.scopePaths == [link.path, SearchIndexService.canonicalPath(folder)])
    }

    @Test func anExcludedFolderIsStoredByItsRealPathAndLeavesTheIndex() async throws {
        let folder = try temporaryFolder(["keep.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let skipped = folder.appendingPathComponent("skipped", isDirectory: true)
        try FileManager.default.createDirectory(at: skipped, withIntermediateDirectories: false)
        try Data().write(to: skipped.appendingPathComponent("secret.txt"))
        let service = await startedService(folder)
        defer { service.stop() }
        let path = SearchIndexService.canonicalPath(folder)
        #expect(service.engine.index.lookup(path: path + "/skipped/secret.txt") != nil)

        let before = service.engine
        var finished = false
        service.addExcludedFolders([skipped]) { finished = true }
        #expect(!finished)
        await wait { finished }
        #expect(service.excludedFolders.map(\.path) == [path + "/skipped"])
        await wait(10) { service.engine !== before && service.status.state == .ready }
        #expect(service.engine.index.lookup(path: path + "/skipped/secret.txt") == nil)
        #expect(service.engine.index.lookup(path: path + "/keep.txt") != nil)

        service.excludedFolders.forEach(service.removeExcludedFolder)
        #expect(service.excludedFolders.isEmpty)
    }

    func startedService(_ folder: URL) async -> SearchIndexService {
        let service = SearchIndexService(roots: [folder.path])
        service.start()
        await wait(10) { service.status.state == .ready }
        return service
    }

    @Test func typingInQuickSearchTableContinuesInField() throws {
        let quick = QuickSearchViewController(service: SearchIndexService(roots: []))
        let window = window(quick)
        defer { window.close() }
        quick.field.stringValue = "re"
        window.makeFirstResponder(quick.results.tableView)
        #expect(quick.handleTableKey(key("p", code: 35, in: window)))
        #expect(quick.field.currentEditor()?.string == "rep")
    }
}

/// 창을 띄우지 않고 떠 있는 창처럼 군다.
private final class VisibleWindow: NSWindow {
    override var isVisible: Bool { true }
}
