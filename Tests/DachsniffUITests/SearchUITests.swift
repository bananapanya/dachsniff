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

    @Test func typingInQuickSearchTableContinuesInField() throws {
        let quick = QuickSearchViewController(service: SearchIndexService(roots: []))
        let window = window(quick)
        defer { window.close() }
        quick.field.stringValue = "re"
        window.makeFirstResponder(quick.results.tableView)
        #expect(quick.handleTableKey(key("p", code: 35, in: window)))
        #expect(quick.field.currentEditor()?.string == "rep")
    }

    @Test func closingTagPanelKeepsTypedTag() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.txt")
        let center = TagCenter(customTags: CustomTagStore(fileURL: folder.appendingPathComponent("tags.json")))
        let editor = TagEditorViewController(urls: [file], center: center)
        let presenter = TagEditorPresenter()
        let panel = presenter.makePanel(editor, title: "태그")
        await pause(0.2)
        func tokenField(in view: NSView) -> NSTokenField? { (view as? NSTokenField) ?? view.subviews.lazy.compactMap(tokenField).first }
        let field = try #require(tokenField(in: editor.view))
        panel.makeFirstResponder(field)
        let text = try #require(field.currentEditor() as? NSTextView)
        text.insertText("검토중", replacementRange: text.selectedRange())
        panel.close()
        await wait { !TagService().tags(of: file).isEmpty }
        #expect(TagService().tags(of: file).map(\.name) == ["검토중"])
    }
}
