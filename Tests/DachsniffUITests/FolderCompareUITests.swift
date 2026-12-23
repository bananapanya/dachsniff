import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 폴더 비교 창과 그 창을 여는 명령.
extension BrowsingUITests {
    /// "경로": "내용"으로 임시 폴더를 만든다. "/"로 끝나는 경로는 빈 폴더다.
    private func folder(_ files: [String: String], later: TimeInterval = 0) throws -> URL {
        let root = try temporaryFolder([])
        for (path, contents) in files {
            let url = root.appendingPathComponent(path)
            let parent = path.hasSuffix("/") ? url : url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            guard !path.hasSuffix("/") else { continue }
            try Data(contents.utf8).write(to: url)
            let date = Date(timeIntervalSince1970: 1_750_000_000 + later)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        return root
    }

    private func comparing(_ left: URL, _ right: URL?) -> (FolderCompareViewController, NSWindow) {
        let operations = FileOperationCoordinator(pasteboard: PasteboardService(pasteboard: DebugSnapshot.pasteboard))
        let controller = FolderCompareViewController(folders: BothSides(left: left, right: right), fileOperations: operations)
        return (controller, window(controller))
    }

    private func finishComparing(_ controller: FolderCompareViewController) async {
        controller.compare()
        await wait { controller.session.state == .compared && !controller.session.isRunning }
    }

    private func names(_ controller: FolderCompareViewController) -> [String] {
        controller.results.rows.map(\.path)
    }

    /// 복사 단추의 글자. 크기는 시스템 언어에 따라 달리 적힌다.
    private func copyTitle(_ side: FolderCompareSide, _ count: Int, bytes: Int64) -> String {
        "\(FolderCompareText.name(of: side))으로 \(count)개 복사 (\(BrowserStatusText.bytes(bytes)))"
    }

    @Test func comparesTwoFoldersAndCopiesWhatIsMissing() async throws {
        let left = try folder(["a": "1", "sub/b": "2", "touched": "same"])
        let right = try folder(["c": "3", "sub/": "", "touched": "same"], later: 100)
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        #expect(controller.compareButton.isEnabled)
        await finishComparing(controller)

        // 날짜만 다른 파일은 내용을 읽어 본 뒤 빠진다.
        #expect(names(controller) == ["a", "c", "sub/b"])
        #expect(FolderCompareFilter.allCases.map { controller.filterControl.label(forSegment: $0.rawValue) }
            == ["전체 3", "왼쪽에만 2", "오른쪽에만 1", "다름 0"])
        #expect(controller.copyButtons.map(\.title) == BothSides(left: copyTitle(.left, 1, bytes: 1), right: copyTitle(.right, 2, bytes: 2)))

        // 고르면 고른 것만 복사한다. 그쪽에만 있는 항목은 되돌려 보낼 것이 없다.
        controller.results.tableView.selectRowIndexes([0], byExtendingSelection: false)
        #expect(controller.copyButtons.map(\.title) == BothSides(left: "왼쪽으로 복사", right: copyTitle(.right, 1, bytes: 1)))
        #expect(controller.copyButtons.map(\.isEnabled) == BothSides(left: false, right: true))
        controller.copyToRight(nil)
        #expect(controller.copying.count == 1)
        await wait { controller.copying.isEmpty }
        #expect(names(controller) == ["c", "sub/b"])
        #expect(controller.statusLabel.stringValue == "오른쪽으로 1개를 복사했습니다.")
        #expect(FileManager.default.fileExists(atPath: right.appendingPathComponent("a").path))
        // 고른 줄이 복사되어 사라지면 단추는 빠진 것 전부를 복사한다. 두 번 클릭의 두 번째가 그것을 누르지 않게 한다.
        #expect(controller.copyButtons.right.title == copyTitle(.right, 1, bytes: 1))
        controller.copyButtons.right.performClick(nil)
        #expect(controller.copying.isEmpty)
        await pause(NSEvent.doubleClickInterval)
        // 이 창에서 한 복사는 이미 반영했으므로 다시 비교하라고 하지 않는다.
        #expect(!controller.isOutdated)
        #expect(names(controller) == ["c", "sub/b"])

        controller.copyButtons.right.performClick(nil)
        #expect(controller.copying.count == 1)
        await wait { controller.copying.isEmpty }
        #expect(names(controller) == ["c"])
        #expect(FileManager.default.contents(atPath: right.appendingPathComponent("sub/b").path) == Data("2".utf8))
        #expect(FileManager.default.fileExists(atPath: right.appendingPathComponent("c").path))
    }

    @Test func asksBeforeReplacingInAComparison() async throws {
        let left = try folder(["a": "left"], later: 100), right = try folder(["a": "right side"])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        await finishComparing(controller)
        var questions: [String] = []
        controller.confirm = { title, _, reply in
            questions.append(title)
            reply(false)
        }
        controller.copyToRight(nil)
        #expect(questions == ["오른쪽에 있는 항목 1개를 바꿀까요?"])
        #expect(controller.copying.isEmpty)

        // 더 최신인 왼쪽을 덮어쓰는 일은 직접 골라야만 한다.
        #expect(!controller.copyButtons.left.isEnabled)
        controller.results.tableView.selectRowIndexes([0], byExtendingSelection: false)
        #expect(controller.copyButtons.left.title == copyTitle(.left, 1, bytes: 10))
        #expect(FileManager.default.contents(atPath: right.appendingPathComponent("a").path) == Data("right side".utf8))
    }

    @Test func saysWhenAnotherOperationChangesAComparedFolder() async throws {
        let left = try folder(["sub/a": "1"]), right = try folder([:]), elsewhere = try folder([:])
        defer { [left, right, elsewhere].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        await finishComparing(controller)

        var isDone = false
        controller.fileOperations.perform(.newFolder(in: elsewhere, name: "new"), window: nil) { _ in isDone = true }
        await wait { isDone }
        await pause(0.05)
        #expect(!controller.isOutdated)
        controller.fileOperations.perform(.newFolder(in: left.appendingPathComponent("sub"), name: "new"), window: nil)
        await wait { controller.isOutdated }
        #expect(controller.statusLabel.stringValue == "폴더 내용이 바뀌었습니다. 다시 비교하세요.")
        await finishComparing(controller)
        #expect(!controller.isOutdated)

        // 비교하는 동안 끝난 작업도 놓치지 않는다. 알림이 비교를 시작한 뒤에 오도록, 끝날 때까지 메인 스레드를 막는다.
        let added = left.appendingPathComponent("sub/during")
        controller.fileOperations.perform(.newFolder(in: left.appendingPathComponent("sub"), name: "during"), window: nil)
        for _ in 0..<5_000 where !FileManager.default.fileExists(atPath: added.path) { usleep(1000) }
        controller.compare()
        #expect(controller.session.folderKeys == nil)
        await wait { controller.session.state == .compared && controller.isOutdated }
        #expect(controller.statusLabel.stringValue == "폴더 내용이 바뀌었습니다. 다시 비교하세요.")
    }

    @Test func saysWhenAnotherAppChangesAComparedFolder() async throws {
        let left = try folder(["sub/a": "1", "b": "2"]), right = try folder(["sub/": ""])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        await finishComparing(controller)
        func write(_ url: URL) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "printf 9 > \"$1\"", "sh", url.path]
            try process.run()
            process.waitUntilExit()
        }
        // 이 창에서 복사한 파일에는 다른 앱(동기화, 색인)이 손대도 알리지 않는다.
        controller.copyToRight(nil)
        await wait { controller.copying.isEmpty }
        try write(right.appendingPathComponent("sub/a"))
        await pause(2)
        #expect(!controller.isOutdated)
        try write(right.appendingPathComponent("sub/new"))
        await wait(10) { controller.isOutdated }
        #expect(controller.statusLabel.stringValue == "폴더 내용이 바뀌었습니다. 다시 비교하세요.")
    }

    @Test func comparesContentsWhenAsked() async throws {
        let left = try folder(["a": "12345", "b": "12345"]), right = try folder(["a": "12X45", "b": "12345"])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        await finishComparing(controller)
        #expect(controller.emptyLabel.stringValue == "다른 항목이 없습니다.")
        // 기준을 바꾸면 바로 다시 비교한다.
        controller.contentsCheckbox.performClick(nil)
        #expect(controller.session.isRunning)
        await wait { !controller.session.isRunning }
        #expect(controller.results.rows.map(FolderCompareText.status) == ["내용만 다름"])
        #expect(names(controller) == ["a"])
        #expect(controller.emptyLabel.stringValue == "")
        #expect(controller.filterControl.label(forSegment: FolderCompareFilter.different.rawValue) == "다름 1")
        #expect(controller.statusLabel.stringValue == "양쪽에서 항목 4개를 내용까지 비교했습니다.")
        #expect(controller.copyButtons.map(\.isEnabled) == BothSides(left: false, right: false))
        // 다 확인했으면 안내에 덧붙일 말이 없다.
        controller.isOutdated = true
        controller.updateControls()
        #expect(controller.statusLabel.stringValue == "폴더 내용이 바뀌었습니다. 다시 비교하세요.")
        controller.contentsCheckbox.performClick(nil)
        await wait { !controller.session.isRunning }
        #expect(controller.results.rows.isEmpty)
    }

    @Test func aFolderMergedWithGapsStaysInTheList() async throws {
        let left = try folder(["new/a": "1", "new/b": "2"]), right = try folder([:])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        await finishComparing(controller)
        try FileManager.default.createDirectory(at: right.appendingPathComponent("new"), withIntermediateDirectories: true)
        try Data("later".utf8).write(to: right.appendingPathComponent("new/a"))
        controller.fileOperations.conflictPresenter = { conflict, _, reply in
            reply(ConflictResolution(conflict.existing.lastPathComponent == "new" ? .merge : .skip))
        }
        controller.copyToRight(nil)
        await wait { controller.copying.isEmpty }
        #expect(FileManager.default.contents(atPath: right.appendingPathComponent("new/a").path) == Data("later".utf8))
        #expect(FileManager.default.fileExists(atPath: right.appendingPathComponent("new/b").path))
        #expect(names(controller) == ["new"])
        #expect(controller.statusLabel.stringValue == "폴더 내용이 바뀌었습니다. 다시 비교하세요.")
    }

    @Test func explainsWhyNothingIsCompared() async throws {
        let left = try folder(["a": "1"]), right = try folder(["a": "1"])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, nil)
        defer { window.close() }
        controller.compare()
        #expect(controller.emptyLabel.stringValue == "비교할 폴더를 양쪽에 선택하세요.")
        #expect(!controller.compareButton.isEnabled)
        controller.setFolder(left, on: .right)
        await wait { !controller.session.isRunning }
        #expect(controller.emptyLabel.stringValue == "양쪽이 같은 폴더입니다. 서로 다른 폴더를 선택하세요.")
        controller.setFolder(right, on: .right)
        await wait { !controller.session.isRunning }
        #expect(controller.emptyLabel.stringValue == "다른 항목이 없습니다.")
        controller.session.start(left: left, right: right)
        controller.session.stop()
        #expect(controller.emptyLabel.stringValue == "비교를 중단했습니다.")
        #expect(controller.compareButton.title == "다시 비교")
    }

    @Test func takesAFolderDroppedOnEitherSide() async throws {
        let left = try folder(["a": "1"]), right = try folder(["b": "1"])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, nil)
        defer { window.close() }
        func cards(in view: NSView) -> [FolderCompareRootView] {
            view.subviews.flatMap { ($0 as? FolderCompareRootView).map { [$0] } ?? cards(in: $0) }
        }
        func drag(_ urls: URL...) -> DebugDraggingInfo {
            DebugDraggingInfo(urls: urls, location: .zero, mask: [.copy, .move, .link], source: nil, window: window)
        }
        let card = try #require(cards(in: controller.view).last)
        // 파일이나 폴더 여럿은 받지 않는다.
        for refused in [drag(left.appendingPathComponent("a")), drag(left, right)] {
            #expect(card.draggingEntered(refused).isEmpty)
            #expect(!card.performDragOperation(refused))
        }
        #expect(controller.folders.right == nil)
        let folder = URL(fileURLWithPath: right.path, isDirectory: true)
        #expect(card.draggingEntered(drag(folder)) == .link)
        #expect(card.performDragOperation(drag(folder)))
        await wait { controller.session.state == .compared && !controller.session.isRunning }
        #expect(controller.folders.right?.path == right.path)
        #expect(names(controller) == ["a", "b"])
    }

    @Test func comparisonMenuMatchesTheRows() async throws {
        let left = try folder(["a": "1", "both": "left"], later: 100), right = try folder(["b": "1", "both": "right side"])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        await finishComparing(controller)
        var revealed: [String] = []
        controller.onReveal = { item, folder in revealed.append("\(folder.lastPathComponent == left.lastPathComponent ? "left" : "right")/\(item.lastPathComponent)") }
        func menu(_ names: String...) -> [String] {
            controller.contextMenuItems(for: controller.results.rows.filter { names.contains($0.path) })
                .filter { !$0.isSeparatorItem }.map { ($0.action == nil ? "-" : "") + $0.title }
        }
        #expect(menu("a") == ["오른쪽으로 1개 복사", "-왼쪽으로 복사", "왼쪽 항목 보기", "-오른쪽 항목 보기", "정보 가져오기", "경로 복사"])
        #expect(menu("both") == ["오른쪽으로 1개 복사", "왼쪽으로 1개 복사", "왼쪽 항목 보기", "오른쪽 항목 보기", "정보 가져오기", "경로 복사"])
        #expect(menu("a", "b", "both") == ["오른쪽으로 2개 복사", "왼쪽으로 2개 복사", "-왼쪽 항목 보기", "-오른쪽 항목 보기", "정보 가져오기", "경로 복사"])

        // Return은 있는 쪽을 탐색 창에서 보여 주고, 경로 복사는 양쪽 경로를 모두 담는다.
        for row in 0..<3 {
            controller.results.tableView.selectRowIndexes([row], byExtendingSelection: false)
            #expect(controller.handleTableKey(key("\r", code: 36, in: window)))
        }
        #expect(revealed == ["left/a", "right/b", "left/both"])
        // 훑어보기도 있는 쪽만, 양쪽에 다 있으면 왼쪽부터 둘 다 보여 준다. 훑어보기를 띄운 채 화살표로 줄을 옮긴다.
        let preview = controller.previewService
        #expect(preview.urlsProvider() == [left, right].map { $0.appendingPathComponent("both") })
        #expect(preview.keyHandler?(key("\u{F700}", code: 126, in: window)) == true)
        #expect(preview.urlsProvider() == [right.appendingPathComponent("b")])
        #expect(preview.keyHandler?(key("\u{F701}", code: 125, in: window)) == true)
        controller.copyPath(nil)
        #expect(controller.fileOperations.pasteboard.pasteboard.string(forType: .string)
            == [left, right].map { $0.appendingPathComponent("both").path }.joined(separator: "\n"))
    }

    @Test func comparisonTableKeepsSelectionWhileRowsDisappear() throws {
        let view = FolderCompareResultsView(frame: NSRect(x: 0, y: 0, width: 900, height: 200))
        view.layoutSubtreeIfNeeded()
        let item = SeenItem(kind: .file, size: 1, modified: 0)
        let rows = (0..<200).map {
            FolderCompareRow(id: $0, status: .only(.left), paths: BothSides(left: "f\($0)", right: "f\($0)"), items: BothSides(left: item, right: nil))
        }
        view.show(rows, of: nil, copying: [:])
        view.tableView.selectRowIndexes([100, 105], byExtendingSelection: false)
        view.tableView.scrollRowToVisible(110)
        let top = { rows.count - view.rows.count + view.tableView.rows(in: view.tableView.visibleRect).location }
        let before = top()
        var selections = 0
        view.onSelectionChange = { selections += 1 }

        // 위쪽 50줄과 고른 줄 하나가 사라진다.
        view.show(rows.filter { $0.id >= 50 && $0.id != 105 }, of: nil, copying: [:])
        #expect(view.selectedRows.map(\.id) == [100])
        #expect(selections == 1)
        #expect(top() == before || top() == before + 1)
        #expect(view.rows[view.tableView.rows(in: view.tableView.visibleRect).location].id >= 95)
    }

    /// 이름으로 거르면 보이는 줄만 세고 복사한다.
    @Test func narrowsAComparisonByName() async throws {
        let left = try folder(["사진/바다.jpg": "123", "사진/산.png": "12", "문서/바다 기록.txt": "1", "both.jpg": "left"], later: 100)
        let right = try folder(["사진/": "", "문서/": "", "both.jpg": "right side"])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let (controller, window) = comparing(left, right)
        defer { window.close() }
        await finishComparing(controller)
        #expect(controller.results.rows.count == 4)
        func labels() -> [String?] { FolderCompareFilter.allCases.map { controller.filterControl.label(forSegment: $0.rawValue) } }

        // "/"와 ⌘F로 들어간다.
        controller.results.tableView.keyDown(with: key("/", code: 44, in: window))
        #expect(controller.nameField.currentEditor() != nil)
        // 메뉴의 찾기는 첫 응답자에서 위로 올라가며 받을 곳을 찾는다.
        window.makeFirstResponder(controller.results.tableView)
        #expect(controller.results.tableView.tryToPerform(#selector(BrowserViewController.findInPane(_:)), with: nil))
        #expect(controller.nameField.currentEditor() != nil)
        controller.setNameFilter("jpg")
        #expect(Set(names(controller)) == ["사진/바다.jpg", "both.jpg"])
        #expect(labels() == ["전체 2", "왼쪽에만 1", "오른쪽에만 0", "다름 1"])
        // 초성과 폴더 이름도 되고, 낱말은 순서와 관계없이 모두 맞아야 한다.
        controller.setNameFilter("ㅂㄷ 사진")
        #expect(names(controller) == ["사진/바다.jpg"])
        #expect(controller.copyButtons.right.title == copyTitle(.right, 1, bytes: 3))
        controller.setNameFilter("없는 이름")
        #expect(controller.emptyLabel.stringValue == "해당하는 항목이 없습니다.")
        #expect(!controller.copyButtons.right.isEnabled)

        // 다시 비교해도 남고, 보이는 것만 복사한다.
        controller.setNameFilter("바다")
        await finishComparing(controller)
        #expect(Set(names(controller)) == ["사진/바다.jpg", "문서/바다 기록.txt"])
        await pause(NSEvent.doubleClickInterval)
        controller.copyButtons.right.performClick(nil)
        await wait { controller.copying.isEmpty }
        #expect(FileManager.default.fileExists(atPath: right.appendingPathComponent("사진/바다.jpg").path))
        #expect(!FileManager.default.fileExists(atPath: right.appendingPathComponent("사진/산.png").path))
        #expect(names(controller).isEmpty)

        // Return은 아무 줄도 고르지 않고 표로, Esc는 지우고 표로 간다.
        let editor = NSTextView()
        editor.string = "산"
        controller.findInPane(nil)
        #expect(controller.control(controller.nameField, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(names(controller) == ["사진/산.png"] && controller.results.selectedRows.isEmpty)
        #expect(window.firstResponder === controller.results.tableView)
        #expect(controller.control(controller.nameField, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        #expect(controller.nameField.stringValue.isEmpty && names(controller).count == 2)

        // 다른 폴더를 비교할 때 옛 낱말에 가려지지 않는다.
        controller.setNameFilter("산")
        controller.setFolder(left.appendingPathComponent("사진", isDirectory: true), on: .left)
        #expect(controller.nameField.stringValue.isEmpty)
        await wait { !controller.session.isRunning }
    }

    @Test func tellsWhenContentsAreChecked() async throws {
        let left = try folder(["a": "12345"]), right = try folder(["a": "12345"])
        defer { [left, right].forEach { try? FileManager.default.removeItem(at: $0) } }
        let session = FolderCompareSession()
        var finished = 0
        session.onContentsChecked = { finished += 1 }
        session.start(left: left, right: right)
        await wait { session.state == .compared && !session.isRunning }
        #expect(finished == 0)
        session.start(left: left, right: right, checksContents: true)
        await wait { finished > 0 }
        #expect(finished == 1 && session.remainingSeconds == nil)
        session.start(left: left, right: right, checksContents: true)
        session.stop()
        await pause(0.2)
        #expect(finished == 1)
    }

    @Test func helperWindowsKeepTheirSize() throws {
        let defaults = try #require(UserDefaults(suiteName: "dachsniff-ui-size-\(UUID().uuidString)"))
        let memory = WindowSizeMemory(key: "size", defaults: defaults)
        func window() -> NSWindow {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 300, height: 200)
            return window
        }
        func size(_ window: NSWindow) -> NSSize { window.contentRect(forFrameRect: window.frame).size }
        let first = window()
        memory.restore(first)
        #expect(size(first) == NSSize(width: 500, height: 400))
        first.setContentSize(NSSize(width: 620, height: 430))
        memory.save(first)
        let second = window()
        memory.restore(second)
        #expect(size(second) == NSSize(width: 620, height: 430))
        // 너무 작거나 읽을 수 없는 값은 고쳐 쓰거나 버린다.
        defaults.set("{10, 10}", forKey: "size")
        memory.restore(second)
        #expect(size(second) == NSSize(width: 300, height: 200))
        defaults.set("엉뚱한 값", forKey: "size")
        memory.restore(second)
        #expect(size(second) == NSSize(width: 300, height: 200))
        // 모니터가 여럿이면 `NSScreen.main`은 창이 놓인 화면이 아닐 수 있다.
        if let screen = second.screen ?? .main {
            defaults.set("{90000, 90000}", forKey: "size")
            memory.restore(second)
            #expect(second.frame.width <= screen.visibleFrame.width && second.frame.height <= screen.visibleFrame.height)
        }
    }

    /// 줄이 많으면 백그라운드에서 거르고, 그동안 앞의 결과를 보인다.
    @Test func matchesManyNamesInTheBackground() async throws {
        let item = SeenItem(kind: .file, size: 1, modified: 0)
        func rows(_ ids: Range<Int>) -> [FolderCompareRow] {
            ids.map {
                let path = $0 % 2 == 0 ? "짝/\($0).jpg" : "홀/\($0).txt"
                return FolderCompareRow(id: $0, status: .only(.left), paths: BothSides(left: path, right: path), items: BothSides(left: item, right: nil))
            }
        }
        let matcher = FolderCompareNameMatcher(immediateLimit: 100), all = rows(0..<5_000)
        var changes = 0
        matcher.onChange = { changes += 1 }
        #expect(matcher.rows(from: all, generation: 1).count == 5_000 && !matcher.isPending)
        matcher.text = "jpg"
        #expect(matcher.rows(from: all, generation: 1).count == 5_000 && matcher.isPending)
        // 찾는 동안 낱말이 바뀌면 앞의 것은 버린다.
        matcher.text = "txt"
        _ = matcher.rows(from: all, generation: 1)
        await wait { !matcher.isPending }
        await pause(0.1)
        #expect(changes == 1)
        #expect(matcher.rows(from: all, generation: 1).allSatisfy { $0.id % 2 == 1 })
        // 새로 생긴 줄만 견주고, 없어진 줄은 빠진다.
        #expect(matcher.rows(from: rows(4_990..<5_050), generation: 1).count == 30 && !matcher.isPending)
        // 다시 비교하면 거르지 않은 줄을 보이지 않는다.
        #expect(matcher.rows(from: all, generation: 2).isEmpty && matcher.isPending)
        await wait { !matcher.isPending }
        #expect(matcher.rows(from: all, generation: 2).count == 2_500)
        matcher.text = ""
        #expect(matcher.rows(from: all, generation: 2).count == 5_000)
    }
}
