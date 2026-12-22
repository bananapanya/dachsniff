import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 탐색 창에서 폴더 비교를 여는 명령이 고르는 두 폴더.
extension BrowsingUITests {
    @Test func comparesTheFoldersOfPanes() throws {
        let left = URL(fileURLWithPath: "/tmp/dachsniff-ui/left", isDirectory: true)
        let right = URL(fileURLWithPath: "/tmp/dachsniff-ui/right", isDirectory: true)
        var layout = PaneLayout(url: left)
        let single = windowController(layout)
        defer { single.close() }
        func paths(_ folders: BothSides<URL?>?) -> [String?]? { folders.map { [$0.left?.path, $0.right?.path] } }
        #expect(paths(single.foldersToCompare) == [left.path, nil])

        layout.splitPane(layout.activePaneID, axis: .sideBySide, url: right)
        let double = windowController(layout)
        defer { double.close() }
        // 활성 패널이 어느 쪽이든 화면에 놓인 순서를 따른다.
        #expect(paths(double.foldersToCompare) == [left.path, right.path])
        double.focusPreviousPane(nil)
        #expect(paths(double.foldersToCompare) == [left.path, right.path])
        var opened: BothSides<URL?>?
        double.onCompareFolders = { opened = $0 }
        double.compareFolders(nil)
        #expect(paths(opened) == [left.path, right.path])

        layout.splitPane(layout.activePaneID, axis: .stacked, url: left)
        let triple = windowController(layout)
        defer { triple.close() }
        #expect(triple.foldersToCompare == nil)
        // 셋 이상이면 활성 패널(여기서는 마지막)과 비교할 패널을 고른다.
        let choices = triple.comparablePanesMenu.items
        #expect(choices.map(\.title) == ["비교 · 패널 1 · \(left.path)", "비교 · 패널 2 · \(right.path)"])
        triple.onCompareFolders = { opened = $0 }
        #expect(NSApp.sendAction(try #require(choices[1].action), to: choices[1].target, from: choices[1]))
        #expect(paths(opened) == [right.path, left.path])
    }

    @Test func comparesTwoSelectedFolders() async throws {
        let root = try temporaryFolder(["file"])
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["one", "two"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: false)
        }
        let controller = windowController(PaneLayout(url: root))
        defer { controller.close() }
        let browser = try #require(controller.activeBrowser)
        await wait { browser.shownFolder != nil }
        func select(_ names: String...) { browser.activeView.select(names.map { root.appendingPathComponent($0) }) }

        select("one", "two")
        #expect(controller.selectedFolders.map(\.lastPathComponent) == ["one", "two"])
        #expect(controller.foldersToCompare?.right?.lastPathComponent == "two")
        // 하나만 골랐으면 그 폴더를 왼쪽에 두고 나머지는 창에서 고른다.
        select("two")
        #expect(controller.foldersToCompare?.left?.lastPathComponent == "two")
        #expect(controller.foldersToCompare?.right == nil)
        select("one", "file")
        #expect(controller.selectedFolders.isEmpty)
        #expect(controller.foldersToCompare?.left?.lastPathComponent == root.lastPathComponent)
    }
}
