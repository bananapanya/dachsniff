import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 폴더가 계속 바뀌는 동안의 다시 읽기와, 가려진 탭의 갱신 미루기.
extension BrowsingUITests {
    @Test func columnFinishesLoadingWhileFolderKeepsChanging() async {
        let column = BrowserColumn(directory: URL(fileURLWithPath: "/tmp/dachsniff-ui", isDirectory: true), width: 200, sort: (.name, true))
        let gate = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var starts = 0, cancelled = 0
        let loaded = items(["a", "b"])
        let loader: BrowserColumn.Loader = { _, _, token in
            lock.withLock { starts += 1 }
            gate.wait()
            if token.isCancelled { lock.withLock { cancelled += 1 } }
            return loaded
        }
        column.load(using: loader, includeHidden: false)
        for _ in 0..<5 {
            await pause(0.02)
            column.refresh(using: loader, includeHidden: false)
        }
        #expect(lock.withLock { starts } == 1)
        gate.signal()
        await wait { column.isLoaded }
        #expect(column.items.count == 2)
        // 읽는 동안 온 변경은 몇 번이든 한 번 더 읽어 반영한다.
        await wait { lock.withLock { starts } == 2 }
        gate.signal()
        await wait { column.loading == nil }
        await pause(0.2)
        #expect(lock.withLock { starts } == 2)
        #expect(lock.withLock { cancelled } == 0)
    }

    @Test func folderChangeDuringLoadReadsOnceMore() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.loadFolder()
        let generation = browser.loadGeneration
        let load = try #require(browser.folderLoad)
        browser.refreshFolder()
        browser.refreshFolder()
        #expect(browser.loadGeneration == generation)
        #expect(!load.isCancelled)
        await wait { browser.loadGeneration == generation + 1 && !browser.isLoadingFolder }
        #expect(browser.loadGeneration == generation + 1)
        #expect(!browser.reloadsAfterLoad)
    }

    @Test func hiddenTabCatchesUpWhenShownAgain() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let browser = BrowserViewController(startURL: folder)
        let host = NSViewController()
        host.view = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let window = window(host)
        defer { window.close() }
        host.view.addSubview(browser.view)
        await wait { browser.shownFolder != nil }
        browser.view.removeFromSuperview()
        try Data().write(to: folder.appendingPathComponent("b.txt"))
        browser.folderDidChange(folder, .init(changedNames: ["b.txt"]))
        await pause(0.2)
        #expect(browser.deferredListing)
        #expect(browser.activeView.itemCount == 1)
        host.view.addSubview(browser.view)
        browser.showDeferredChanges()
        await wait { browser.activeView.itemCount == 2 }
        #expect(browser.activeView.itemCount == 2)
        #expect(!browser.deferredListing)
    }

    @Test func dropIsJudgedAgainWhenReleased() throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let target = folder.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let info = DebugDraggingInfo(urls: [folder.appendingPathComponent("a.txt")], location: .zero, mask: [.copy, .move], source: nil, window: nil)
        #expect(FileDragSupport.decision(info, into: target) == .transfer(.move))
        try FileManager.default.removeItem(at: target)
        #expect(FileDragSupport.decision(info, into: target) == .transfer(.move))
        #expect(FileDragSupport.decision(info, into: target, isDropping: true) == .refuse)
        // 다음 끌기는 앞 끌기의 파일을 이어받지 않는다.
        let next = DebugDraggingInfo(urls: [folder], location: .zero, mask: [.copy, .move], source: nil, window: nil)
        #expect(FileDragSupport.fileURLs(next).map(\.lastPathComponent) == [folder.lastPathComponent])
        DebugDraggingInfo.releasePasteboard()
    }
}
