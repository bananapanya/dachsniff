import Foundation
import Testing
@testable import DachsniffCore

@Suite struct BrowserLibraryTests {
    @Test func savedQuerySurvivesRestartAndHistoryClearing() throws {
        let suite = "tests.library.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = BrowserLibrary(defaults: defaults)
        let box = try FileOperationSandbox()
        let file = try box.file("file")
        library.remember(file, as: .files)
        library.remember(box.root, as: .folders)
        library.remember(try box.file("second"), as: .files)
        library.remember(file, as: .files)
        #expect(library.recent(.files).map(\.lastPathComponent) == ["file", "second"])
        #expect(library.recent(.folders).count == 1)
        var request = PaneSearchRequest(text: "", scope: .folder(box.root), includesContent: true)
        #expect(SmartFolder(name: "빈 검색", request: request) == nil)
        request.tag = FinderTag(name: "보류", color: .blue)
        #expect(SmartFolder(name: " ", request: request) == nil)
        let smart = try #require(SmartFolder(name: "내 폴더", request: request))
        #expect(smart.folder == box.root)
        #expect(smart.tag == request.tag)
        #expect(smart.includesContent)
        library.save(smart)
        library.clearRecent()
        let next = BrowserLibrary(defaults: defaults)
        #expect(next.smartFolders == [smart])
        #expect(next.recent(.files).isEmpty)
        #expect(next.recent(.folders).isEmpty)
        next.remove(smart)
        #expect(BrowserLibrary(defaults: defaults).smartFolders.isEmpty)
    }

    @Test func registeredTemplatesAreIndependentOfRecentItems() throws {
        let suite = "tests.templates.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = BrowserLibrary(defaults: defaults)
        let box = try FileOperationSandbox()
        let file = try box.file("양식.md", "# 제목")
        library.setTemplate(file, registered: true)
        library.setTemplate(file, registered: true)
        library.clearRecent()
        let next = BrowserLibrary(defaults: defaults)
        #expect(next.templates == [file])
        next.setTemplate(file, registered: false)
        #expect(library.templates.isEmpty)
        #expect(box.read("양식.md") == "# 제목")
    }

    @Test func reopenInReverseOrderAndRecoverOriginalPosition() throws {
        let box = try FileOperationSandbox()
        var layout = PaneLayout(url: box.url("a"))
        let first = layout.addTab(url: box.url("b"))
        let second = layout.addTab(url: box.url("c"))
        let b = try #require(first)
        let c = try #require(second)
        var closed = ClosedTabs()
        closed.remember(b, in: layout)
        layout.closeTab(b)
        closed.remember(c, in: layout)
        layout.closeTab(c)
        closed.reopen(in: &layout)
        #expect(layout.activeTab.url == box.url("c"))
        closed.reopen(in: &layout)
        #expect(layout.activeTab.url == box.url("b"))
        #expect(layout.activePane.tabs.map(\.url) == ["a", "b", "c"].map(box.url))
        #expect(closed.isEmpty)
    }

    @Test func reopenInSurvivingPane() throws {
        let box = try FileOperationSandbox()
        var layout = PaneLayout(url: box.root)
        layout.splitPane(layout.activePaneID, axis: .sideBySide, url: box.url("closed"))
        var closed = ClosedTabs()
        closed.remember(layout.activeTab.id, in: layout)
        layout.closeTab(layout.activeTab.id)
        closed.reopen(in: &layout)
        #expect(layout.activeTab.url == box.url("closed"))
        #expect(layout.paneCount == 1)
    }

    @Test func treeRowsPreserveHeadersDepthAndSelectionKeys() throws {
        let box = try FileOperationSandbox()
        let parent = try box.folder("a")
        let nested = try box.folder("a/b")
        let child = try box.file("a/b/file")
        let items = [parent, nested, child].compactMap { DirectoryLoader().item(at: $0) }
        try #require(items.count == 3)
        let sections = [ItemSection(id: "group", title: "폴더", items: [items[0]])]
        let rows = SectionedRows(sections: sections) { $0.url.path == parent.path ? [items[1]] : [items[2]] }
        #expect(rows.header(at: 0)?.title == "폴더")
        #expect(rows.depth(of: parent) == 0)
        #expect(rows.depth(of: nested) == 1)
        #expect(rows.depth(of: child) == 2)
        #expect(rows.row(of: child) == 3)
        #expect(SectionedRows(sections: sections).row(of: child) == nil)
    }

    @Test func symbolicLinkIsIdentifiedEvenAfterSizeUpdate() throws {
        let box = try FileOperationSandbox()
        let target = try box.folder("folder")
        let link = box.url("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let item = try #require(DirectoryLoader().item(at: link))
        #expect(item.with(size: 42).isLink)
        #expect(try FileInfoLoader().load(link).linkTarget?.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path)
    }
}
