import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 한글은 입력란 밖에서는 자모로, 입력란 안에서는 조합 중인 글자로 온다.
extension BrowsingUITests {
    private func press(_ text: String, in view: NSView) throws {
        let window = try #require(view.window)
        window.makeFirstResponder(view)
        for character in text { view.keyDown(with: key(String(character), code: 0, in: window)) }
    }

    /// 입력기처럼 조합 중인 글자를 바꾼다. 빈 문자열이면 조합하던 글자를 지운다.
    private func compose(_ text: String, in editor: NSTextView) {
        editor.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    @Test(arguments: [("ㅎㅏㄴ", "한글.txt"), ("ㅂㅗㄱ", "보고서.txt"), ("al", "alpha.txt")])
    func listAndColumnSelectByTypedKeys(_ keys: String, _ expected: String) async throws {
        let files = items(["alpha.txt", "가나다.txt", "보고서.txt", "한글.txt"])
        let list = FileListViewController(settings: .standard, interactions: nil)
        let listWindow = window(list)
        defer { listWindow.close() }
        list.show(files, keepingState: false)
        try press(keys, in: list.tableView)
        #expect(list.selectedItems.map(\.name) == [expected])

        let columns = ColumnViewController(loader: { _, _, _ in files })
        let columnWindow = window(columns)
        defer { columnWindow.close() }
        let folder = URL(fileURLWithPath: "/tmp/dachsniff-ui", isDirectory: true)
        columns.showPath(folder, root: folder)
        let column = try #require(columns.columns.last)
        await wait { column.items.count == files.count }
        try press(keys, in: column.tableView)
        #expect(columns.selectedItems.map(\.name) == [expected])
    }

    @Test(arguments: [("ㅅㅏㅈ", "사진 모음"), ("ㅎㅏㄴㅡ", "하늘"), ("al", "Alpha")])
    func sidebarSelectsByTypedKeys(_ keys: String, _ expected: String) throws {
        let root = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = ["Alpha", "사진 모음", "하늘"].map { root.appendingPathComponent($0, isDirectory: true) }
        for folder in folders { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
        let controller = windowController(PaneLayout(url: root), favorites: folders)
        defer { controller.close() }
        let table = controller.sidebar.outlineView
        try press(keys, in: table)
        #expect((table.item(atRow: table.selectedRow) as? SidebarItem)?.title == expected)
    }

    @Test func folderFilterFollowsTheSyllableBeingComposed() async throws {
        let folder = try temporaryFolder(["보고서.txt", "보리.txt", "사진.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        browser.filterCurrentFolder(nil)
        let editor = try #require(window.firstResponder as? NSTextView)
        func names() -> Set<String> { Set(browser.activeView.items.map(\.name)) }

        compose("ㅂ", in: editor)
        compose("보", in: editor)
        await wait { names().count == 2 }
        #expect(names() == ["보고서.txt", "보리.txt"])
        compose("복", in: editor)
        await wait { names().count == 1 }
        #expect(names() == ["보고서.txt"])
        // 목록을 걸러도 조합이 끊기지 않는다.
        #expect(editor.hasMarkedText() && editor.string == "복")
        compose("", in: editor)
        await wait { names().count == 3 }
        #expect(names().count == 3)
    }

    @Test func searchBarReportsTheSyllableBeingComposed() async throws {
        let bar = SearchBarView(textDelay: 0)
        let controller = NSViewController()
        controller.view = bar
        let window = window(controller)
        defer { window.close() }
        var texts: [String] = []
        bar.onChange = { texts.append($0.text) }
        // 코드로 넣은 글자는 입력이 아니다.
        bar.criteria = .init(text: "사진", scope: .thisMac, includesContent: false)
        bar.focus()
        await pause(0.05)
        #expect(texts.isEmpty)

        let editor = try #require(window.firstResponder as? NSTextView)
        compose("ㅎ", in: editor)
        compose("하", in: editor)
        await wait { texts.last == "하" }
        #expect(texts.last == "하")
        #expect(editor.hasMarkedText() && editor.string == "하")
        editor.insertText("한", replacementRange: NSRange(location: NSNotFound, length: 0))
        await wait { texts.last == "한" }
        #expect(texts.last == "한")
    }

    @Test func quickSearchFollowsTheSyllableBeingComposed() async throws {
        let folder = try temporaryFolder(["메모.txt", "하늘.txt", "한글.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = await startedService(folder)
        defer { service.stop() }
        let quick = QuickSearchViewController(service: service)
        let window = window(quick)
        defer { window.close() }
        func names() -> [String] { quick.results.hits.map(\.name) }
        quick.setQuery("메모")
        quick.prepareForShow()
        await wait { names() == ["메모.txt"] }

        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        compose("ㅎ", in: editor)
        compose("하", in: editor)
        await wait { names() == ["하늘.txt"] }
        #expect(names() == ["하늘.txt"])
        compose("한", in: editor)
        await wait { names() == ["한글.txt"] }
        #expect(names() == ["한글.txt"])
        #expect(editor.hasMarkedText() && editor.string == "한")
    }

    /// 창을 다시 띄우면 입력란에 지난 검색어가 들어간다. 새로 입력한 것이 아니므로 고른 결과를 지킨다.
    @Test func quickSearchKeepsTheChosenResultWhenShownAgain() async throws {
        let folder = try temporaryFolder(["a.txt", "b.txt", "c.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = await startedService(folder)
        defer { service.stop() }
        let quick = QuickSearchViewController(service: service)
        let window = window(quick)
        defer { window.close() }
        quick.prepareForShow()
        quick.setQuery("txt")
        await wait { quick.results.hits.count == 3 }
        quick.results.moveSelection(by: 1)
        let chosen = try #require(quick.results.selectedHit?.name)
        #expect(chosen != quick.results.hits.first?.name)

        quick.prepareForClose()
        window.makeFirstResponder(nil)
        #expect(quick.results.hits.isEmpty)
        quick.prepareForShow()
        await wait { quick.results.hits.count == 3 }
        #expect(quick.results.selectedHit?.name == chosen)
    }
}
