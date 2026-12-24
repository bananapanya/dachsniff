import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 컬럼 보기의 명령 대상과, 파일이 바뀐 뒤의 미리보기.
extension BrowsingUITests {
    /// `folder/sub`까지 연 컬럼 보기. 마지막 두 컬럼이 `folder`와 `folder/sub`이고 `sub/a.txt`를 고른 상태다.
    private func columns(_ folder: URL) async throws -> (BrowserViewController, ColumnViewController, NSWindow) {
        let sub = folder.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: sub.appendingPathComponent("a.txt"))
        let (browser, window) = await browser(folder)
        browser.changeViewSettings { $0.mode = .column }
        let view = try #require(browser.activeView as? ColumnViewController)
        await wait { view.columns.last?.isLoaded == true }
        let parent = try #require(view.columns.last)
        window.makeFirstResponder(parent.tableView)
        parent.tableView.selectRowIndexes([try #require(parent.row(for: sub))], byExtendingSelection: false)
        await wait { view.columns.last !== parent && view.columns.last?.isLoaded == true }
        let child = try #require(view.columns.last)
        window.makeFirstResponder(child.tableView)
        child.tableView.selectRowIndexes([try #require(child.row(for: sub.appendingPathComponent("a.txt")))], byExtendingSelection: false)
        return (browser, view, window)
    }

    /// 상위 컬럼의 이미 고른 폴더를 누르면 선택은 그대로고 포커스만 옮겨 간다.
    @Test func columnCommandsFollowTheFocusedColumn() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, view, window) = try await columns(folder)
        defer { window.close() }
        #expect(browser.itemTargets.map(\.lastPathComponent) == ["a.txt"])
        var notified = 0
        let handler = view.onSelectionChange
        view.onSelectionChange = { notified += 1; handler?() }
        window.makeFirstResponder(view.columns[view.columns.count - 2].tableView)
        #expect(browser.itemTargets.map(\.lastPathComponent) == ["sub"])
        #expect(browser.activeView.actionItemCount == 1)
        #expect(notified == 1)
        #expect(view.columns.last?.selectedItems.map(\.name) == ["a.txt"], "아래 컬럼은 그대로 둔다")
    }

    @Test func leavingAColumnWithoutSelectionUpdatesTheTarget() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, view, window) = try await columns(folder)
        defer { window.close() }
        let child = try #require(view.columns.last)
        child.tableView.deselectAll(nil)
        #expect(browser.itemTargets.isEmpty)
        var notified = 0
        view.onSelectionChange = { notified += 1 }
        child.tableView.keyDown(with: key(String(UnicodeScalar(NSLeftArrowFunctionKey)!), code: 123, in: window))
        #expect(view.activeIndex == view.columns.count - 2)
        #expect(browser.itemTargets.map(\.lastPathComponent) == ["sub"])
        #expect(notified >= 1)
    }

    /// 방금 고른 폴더의 컬럼을 아직 읽고 있어도, 그 폴더로 한 작업의 결과를 고른다.
    @Test func resultIsSelectedWhileTheChosenFolderLoads() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, view, window) = try await columns(folder)
        defer { window.close() }
        let parent = view.columns[view.columns.count - 2]
        window.makeFirstResponder(parent.tableView)
        parent.tableView.deselectAll(nil)
        parent.tableView.selectRowIndexes([try #require(parent.row(for: folder.appendingPathComponent("sub")))], byExtendingSelection: false)
        #expect(!browser.hasCurrentListing)

        browser.duplicateSelectedItems(nil)

        await wait { parent.selectedItems.map(\.name) == ["sub 복사본"] }
        #expect(parent.selectedItems.map(\.name) == ["sub 복사본"])
    }

    @Test func columnPreviewFollowsTheChangedFile() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, view, window) = try await columns(folder)
        defer { window.close() }
        let file = folder.appendingPathComponent("sub/a.txt")
        browser.changeViewSettings { $0.showsPreview = true }
        let preview = try #require(view.previewColumn)
        #expect(preview.item.size == 1)
        try Data(count: 5_000).write(to: file)
        browser.folderDidChange(folder.appendingPathComponent("sub", isDirectory: true), .init(changedNames: ["a.txt"]))
        await wait { view.previewColumn?.item.size == 5_000 }
        #expect(view.previewColumn === preview)
        #expect(preview.item.size == 5_000)
        await wait { self.texts(in: preview).contains { $0.contains("5 KB") } }
        #expect(texts(in: preview).contains { $0.contains("5 KB") })
    }

    @Test func previewPaneFollowsTheChangedFile() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        let file = folder.appendingPathComponent("a.txt")
        browser.activeView.select([file])
        browser.changeViewSettings { $0.showsPreview = true }
        let pane = try #require(browser.content.previewPane)
        await wait { self.texts(in: pane.view).contains { $0.contains("5 bytes") } }
        try Data(count: 5_000).write(to: file)
        browser.folderDidChange(folder, .init(changedNames: ["a.txt"]))
        await wait { self.texts(in: pane.view).contains { $0.contains("5 KB") } }
        #expect(texts(in: pane.view).contains { $0.contains("5 KB") })
    }

    /// 도구 막대 단추는 미리보기를 켜고 끄며, 다른 경로(메뉴, 폴더 이동)로 바뀐 상태도 따라간다.
    @Test func previewButtonTogglesAndFollowsTheFolderSetting() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let sub = folder.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let (browser, window) = await browser(folder)
        defer { window.close() }
        let button = browser.toolbar.previewButton
        #expect(!button.showsAccentBackground)
        button.performClick(nil)
        #expect(browser.content.isPreviewVisible)
        #expect(button.showsAccentBackground)
        browser.navigate(to: sub)
        await wait { !button.showsAccentBackground }
        #expect(!button.showsAccentBackground, "설정하지 않은 폴더에서는 꺼진 모양이다")
        #expect(!browser.content.isPreviewVisible)
        browser.goBack(nil)
        await wait { button.showsAccentBackground }
        #expect(button.showsAccentBackground)
        browser.togglePreviewPane(nil)
        #expect(!button.showsAccentBackground)
        #expect(!browser.content.isPreviewVisible)
    }

    /// 좁아지면 터미널, 공유, 미리보기 순으로 접고 검색은 남긴다.
    @Test func previewButtonCollapsesAfterTheOtherActions() {
        // 창에 넣으면 창의 제약이 너비를 되돌리므로 도구 막대만 만든다.
        let action = #selector(NSResponder.cancelOperation(_:))
        let toolbar = BrowserToolbar(target: NSResponder(), pathBar: NSView(), back: action, forward: action, up: action,
                                     preview: action, terminal: action, share: action, search: action)
        var shownCounts: Set<Int> = []
        for width in stride(from: CGFloat(900), through: 240, by: -10) {
            toolbar.view.setFrameSize(NSSize(width: width, height: BrowserToolbarView.height))
            toolbar.view.needsLayout = true
            toolbar.view.layoutSubtreeIfNeeded()
            let shown = [toolbar.previewButton, toolbar.shareButton, toolbar.terminalButton].map { !$0.isHidden }
            #expect(shown == shown.sorted { $0 && !$1 }, "너비 \(width)")
            #expect(!toolbar.searchButton.isHidden)
            shownCounts.insert(shown.filter { $0 }.count)
        }
        #expect(shownCounts == [0, 1, 2, 3])
    }

    @Test func refreshedLookupReportsTheNewValueOnce() async {
        var reads: [String: Int] = [:]
        let lock = NSLock()
        let lookup = BoundedLookup<Int>(label: "test.lookup", countLimit: 10) { path in
            lock.withLock { reads[path, default: 0] += 1; return reads[path]! }
        }
        #expect(lookup.value(forPath: "/a") { -1 } == 1)
        var arrived: [Set<String>] = []
        let observation = lookup.observe { arrived.append($0) }
        lookup.refresh(["/a", "/never-read"])
        #expect(lookup.value(forPath: "/a") { -1 } >= 1, "새 값이 올 때까지 자리 표시로 돌아가지 않는다")
        await wait { !arrived.isEmpty }
        #expect(arrived == [["/a"]])
        #expect(lookup.value(forPath: "/a") { -1 } == 2)
        #expect(lock.withLock { reads["/never-read"] } == nil)
        observation.cancel()
    }

    private func texts(in view: NSView) -> [String] {
        (view as? NSTextField).map { [$0.stringValue] } ?? view.subviews.flatMap(texts)
    }
}
