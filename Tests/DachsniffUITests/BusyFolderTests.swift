import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 파일이 계속 바뀌는 큰 폴더에서 같은 일을 되풀이하지 않는지.
extension BrowsingUITests {
    /// 정렬을 바꾼 뒤의 갱신이 옛 순서에서 다시 시작하면, 파일 하나가 바뀔 때마다 폴더 전체를 정렬한다.
    @Test(arguments: [ViewMode.list, .icon, .gallery]) func changedSortBecomesTheOrderThatUpdatesStartFrom(_ mode: ViewMode) async throws {
        let folder = try temporaryFolder(["a", "bbbb", "cc", "ddd"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.changeViewSettings { $0.mode = mode }
        for grouping in [Grouping.none, .kind] {
            browser.changeViewSettings {
                $0.grouping = grouping
                $0.setSort(.name, ascending: true)
            }
            #expect(browser.shownFolder?.items.map(\.name) == ["a", "bbbb", "cc", "ddd"])
            browser.changeViewSettings { $0.setSort(.name, ascending: false) }
            #expect(browser.shownFolder?.items.map(\.name) == ["ddd", "cc", "bbbb", "a"])
            #expect(browser.activeView.items.map(\.name) == ["ddd", "cc", "bbbb", "a"])
        }
        try Data("새 파일".utf8).write(to: folder.appendingPathComponent("bz"))
        browser.folderDidChange(folder, .init(changedNames: ["bz"]))
        await wait { browser.activeView.itemCount == 5 }
        #expect(browser.activeView.items.map(\.name) == ["ddd", "cc", "bz", "bbbb", "a"])
    }

    @Test func headerClickKeepsExpandedFoldersOutOfTheSource() async throws {
        let folder = try temporaryFolder(["a", "b"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let nested = folder.appendingPathComponent("폴더", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data().write(to: nested.appendingPathComponent("안쪽"))
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.changeViewSettings { $0.mode = .list }
        let list = try #require(browser.activeView as? FileListViewController)
        list.toggleTree(try #require(list.items.first { $0.isDirectory }))
        await wait { list.items.count == 4 }
        var layout = list.viewSettings.listColumns
        layout.setSort(.size, ascending: true)
        list.userChangedLayout(layout)
        #expect(list.items.count == 4)
        #expect(list.sourceItems.count == 3)
        #expect(browser.shownFolder?.items == list.sourceItems)
    }

    /// 펼친 폴더에서 온 변경 알림에 목록이 그대로면 다시 그리지 않는다. 뒤이은 위치 복원은 그대로 이어져야 한다.
    @Test func unchangedExpandedFolderIsNotRedrawn() async throws {
        let folder = try temporaryFolder(["a"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let nested = folder.appendingPathComponent("폴더", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data().write(to: nested.appendingPathComponent("안쪽"))
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.changeViewSettings { $0.mode = .list }
        let list = try #require(browser.activeView as? FileListViewController)
        let item = try #require(list.items.first { $0.isDirectory })
        list.toggleTree(item)
        await wait { list.items.count == 3 && list.childRequests.isEmpty }
        let bound = list.onTreeChange
        var changes = 0
        list.onTreeChange = { bound?(); changes += 1 }
        let unchanged = list.refreshCounts.unchanged
        list.reloadChild(item.url)
        await wait { changes == 1 }
        #expect(changes == 1)
        #expect(list.refreshCounts.unchanged == unchanged + 1)
        try Data().write(to: nested.appendingPathComponent("안쪽 2"))
        list.reloadChild(item.url)
        await wait { list.items.count == 4 }
        #expect(list.items.count == 4)
    }

    /// 거르는 시간보다 자주 바뀌는 폴더에서도 결과가 나오고, 마지막 변경까지 반영한다.
    @Test func filterShowsResultsWhileTheFolderKeepsChanging() async throws {
        let list = FileListViewController(settings: ViewSettings(mode: .list), interactions: nil)
        let window = window(list)
        defer { window.close() }
        list.show(items(["사진", "문서"]), keepingState: false)
        let bar = FolderFilterBar(host: list)
        defer { bar.stop() }
        bar.update(text: "사진")
        var shownWhileChanging = false
        for round in 0..<15 {
            list.show(items(["사진", "문서"] + (0...round).map { "사진 \($0)" }), keepingState: true)
            await pause(0.03)
            if bar.matches != nil { shownWhileChanging = true }
        }
        #expect(shownWhileChanging)
        await wait { bar.matches?.count == 16 }
        #expect(bar.matches?.count == 16)
        // 다른 목록을 받으면 앞 목록의 결과는 버린다.
        list.show(items(["문서"]), keepingState: true)
        list.show(items(["사진 새것"]), keepingState: false)
        await wait { bar.matches?.map(\.name) == ["사진 새것"] }
        #expect(bar.matches?.map(\.name) == ["사진 새것"])
    }

    // MARK: - 클립보드와 끌기

    @Test func clipboardFilesFollowEveryChange() {
        let pasteboard = NSPasteboard(name: .init("dachsniff-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let service = PasteboardService(pasteboard: pasteboard)
        #expect(service.fileURLs.isEmpty)
        service.copy(items(["a", "b"]).map(\.url))
        #expect(service.fileURLs.map(\.lastPathComponent) == ["a", "b"])
        #expect(service.fileURLs.map(\.lastPathComponent) == ["a", "b"])
        // 다른 앱이 바꾼 내용.
        pasteboard.clearContents()
        pasteboard.setString("글자", forType: .string)
        #expect(service.fileURLs.isEmpty)
        #expect(!service.canPaste)
        service.cut(items(["c"]).map(\.url))
        #expect(service.fileURLs.map(\.lastPathComponent) == ["c"])
    }

    /// 붙지 않은 볼륨 위로 끌어도 곧바로 거절하고, 내장 디스크의 판정은 그대로다.
    @Test func dragOverAnUnavailableVolumeIsRefusedQuickly() throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let target = folder.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let info = DebugDraggingInfo(urls: [folder.appendingPathComponent("a.txt")], location: .zero, mask: [.copy, .move], source: nil, window: nil)
        defer { DebugDraggingInfo.releasePasteboard() }
        let missing = URL(fileURLWithPath: "/Volumes/dachsniff-not-mounted-\(UUID().uuidString)", isDirectory: true)
        #expect(FileDragSupport.decision(info, into: missing) == .refuse)
        #expect(FileDragSupport.decision(info, into: missing) == .refuse)
        #expect(FileDragSupport.decision(info, into: target) == .transfer(.move))
    }
}
