import AppKit
import DachsniffCore

/// 폴더 비교 창의 개발용 스냅샷. `DACHSNIFF_SNAPSHOT_SCENARIO=folder-compare`일 때 쓴다.
///
/// 임시 폴더 둘을 두 패널에 연 탐색 창에서 비교 명령을 부른다. 비교하고, 고르고, 오른쪽으로 복사하고, 실행 취소하고,
/// 항목을 탐색 창에서 보면서 단계마다 `out-단계.png`를 찍고 줄과 단추의 글자를 표준 오류에 적은 뒤, 폴더를 지우고 종료한다.
enum FolderCompareSnapshot {
    static let scenarioName = "folder-compare"

    static var isRequested: Bool {
        DebugSnapshot.isActive && ProcessInfo.processInfo.environment["DACHSNIFF_SNAPSHOT_SCENARIO"] == scenarioName
    }

    private static var observation: Observation?

    static func run(to url: URL, coordinator: WorkspaceCoordinator) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-compare-snapshot-\(UUID().uuidString)", isDirectory: true)
        let left = root.appendingPathComponent("사진 원본", isDirectory: true), right = root.appendingPathComponent("외장 백업", isDirectory: true)
        do {
            try makeFiles(left: left, right: right)
        } catch {
            DebugSnapshot.log("임시 폴더를 만들 수 없습니다: \(error)")
            exit(1)
        }
        var layout = PaneLayout(url: left)
        layout.splitPane(layout.activePaneID, axis: .sideBySide, url: right)
        coordinator.open(WorkspaceState(windows: [WindowState(layout: layout)]), bringToFront: false)
        guard let browser = coordinator.controllers.first else { exit(1) }
        browser.compareFolders(nil)
        browser.compareFolders(nil)
        DebugSnapshot.log("비교 창 \(coordinator.compareWindows.count)개: \(coordinator.compareWindows.map { $0.window?.title ?? "" })")
        let controller = coordinator.compareWindows[0], content = controller.content
        content.confirm = { title, details, reply in
            DebugSnapshot.log("확인: \(title)\n\(details)")
            content.askInSheet(title: title, details: details, reply: reply)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { acceptSheet(of: controller.window) }
        }
        let fileOperations = coordinator.fileOperations
        observation = fileOperations.queue.observeCompletions { result in
            DebugTrashCleanup.note(result)
            for failure in result.failures { DebugSnapshot.log("실패: \(failure)") }
        }

        func finish(_ code: Int32) -> Never {
            try? FileManager.default.removeItem(at: root)
            DebugTrashCleanup.removeLeftovers()
            DebugSnapshot.quit(code)
        }
        let steps: [(String, () -> Void)] = [
            ("results", {}),
            ("filtered", { content.setNameFilter("ㅂㅅ") }),
            ("narrow", {
                content.setNameFilter("")
                controller.window.map { $0.setContentSize($0.contentMinSize) }
            }),
            ("selected", {
                controller.window?.setContentSize(NSSize(width: 1000, height: 600))
                content.results.tableView.selectRowIndexes(IndexSet(0...2), byExtendingSelection: false)
            }),
            ("copied", {
                content.results.tableView.deselectAll(nil)
                content.copyToRight(nil)
            }),
            ("undone", { content.undo(nil) }),
            ("recompared", { content.compare() }),
            ("revealed", {
                for name in ["예전 앨범", "앨범 설명.md"] {
                    content.results.rows.first { $0.path == name }.map { content.reveal($0) }
                }
            }),
            ("same", { content.setFolder(left.appendingPathComponent("2024 제주", isDirectory: true), on: .left)
                content.setFolder(right.appendingPathComponent("2024 제주", isDirectory: true), on: .right) }),
            ("contents", { content.contentsCheckbox.performClick(nil) }),
            ("choose", {
                let empty = coordinator.compareFolders(BothSides(left: left, right: nil))
                DebugSnapshot.capture(empty.window, name: "one-side")
                empty.close()
                DebugSnapshot.log("비교 창 \(coordinator.compareWindows.count)개")
            }),
            ("failed", { content.setFolder(root.appendingPathComponent("없는 폴더", isDirectory: true), on: .right) }),
        ]
        func perform(_ index: Int) {
            guard index < steps.count else {
                let written = controller.window.map { DebugSnapshot.write($0, to: url) } ?? false
                finish(written ? 0 : 1)
            }
            steps[index].1()
            wait(until: {
                !content.session.isRunning && content.copying.isEmpty && !fileOperations.queue.hasUnfinishedOperations
                    && controller.window?.attachedSheet == nil
            }) {
                DebugSnapshot.log("[\(steps[index].0)]\n" + describe(content))
                if steps[index].0 == "revealed" {
                    for pane in browser.layout.panes {
                        let shown = browser.paneArea.browser(forTab: pane.selectedTab.id)
                        let names = shown?.activeView.selectedItems.map(\.name) ?? []
                        let marker = pane.id == browser.layout.activePaneID ? "*" : " "
                        DebugSnapshot.log("\(marker)패널 \(pane.selectedTab.url.lastPathComponent), 선택 \(names)")
                    }
                }
                DebugSnapshot.capture(steps[index].0 == "revealed" ? browser.window : controller.window, name: steps[index].0)
                perform(index + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { perform(0) }
    }

    /// 대치 확인 시트를 찍고 "바꾸기"를 누른다.
    private static func acceptSheet(of window: NSWindow?) {
        guard let window, let sheet = window.attachedSheet else { return DebugSnapshot.log("확인 시트가 없습니다.") }
        DebugSnapshot.capture(sheet, name: "confirm")
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
    }

    private static func wait(until done: @escaping () -> Bool, then action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            done() ? action() : wait(until: done, then: action)
        }
    }

    private static func describe(_ content: FolderCompareViewController) -> String {
        let filters = FolderCompareFilter.allCases.map { content.filterControl.label(forSegment: $0.rawValue) ?? "" }
        let buttons = [content.copyButtons.left, content.copyButtons.right, content.compareButton].map { $0.title + ($0.isEnabled ? "" : "(꺼짐)") }
        return (["  보기: " + filters.joined(separator: " | "), "  단추: " + buttons.joined(separator: " | "),
                 "  상태: \(content.statusLabel.stringValue)", "  빈 화면: \(content.emptyLabel.stringValue)"]
            + content.results.rows.map { "  \($0.path) — \(FolderCompareText.status(of: $0))" }).joined(separator: "\n")
    }

    private static func makeFiles(left: URL, right: URL) throws {
        let day: TimeInterval = 86_400
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        func write(_ folder: URL, _ path: String, _ size: Int, _ days: TimeInterval, _ fill: UInt8 = 1) throws {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: fill, count: size).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: base.addingTimeInterval(days * day)], ofItemAtPath: url.path)
        }
        for index in 1...12 {
            // 5번은 백업이 손상됐다. 크기와 날짜가 같아 내용까지 비교해야 보인다.
            for folder in [left, right] {
                try write(folder, "2024 제주/IMG_\(1000 + index).HEIC", 2_100_000 + index * 13_000, 0, index == 5 && folder == right ? 3 : 1)
            }
        }
        for index in 1...5 { try write(left, "2025 부산/IMG_\(2000 + index).HEIC", 3_400_000, 20) }
        try write(left, "2024 부산 여행/영상/바다 드론 촬영 원본 첫 번째 테이크.mov", 18_000_000, 3)
        try FileManager.default.createDirectory(at: right.appendingPathComponent("2024 부산 여행/영상"), withIntermediateDirectories: true)
        try write(left, "정리 목록.txt", 4_200, 30, 1)
        try write(right, "정리 목록.txt", 3_900, 2, 2)
        try write(left, "앨범 설명.md", 1_000, 1, 1)
        try write(right, "앨범 설명.md", 1_400, 9, 2)
        // 크기는 같고 날짜만 다르다. 앞의 것은 내용도 다르고, 뒤의 것은 같아서 목록에서 빠져야 한다.
        try write(left, "표지.psd", 6_000_000, 5, 1)
        try write(right, "표지.psd", 6_000_000, 4, 2)
        for (folder, days) in [(left, 6.0), (right, 7.0)] { try write(folder, "날짜만 다른 사본.zip", 5_000_000, days) }
        try write(right, "예전 앨범/모음.pdf", 900_000, -200)
        try write(left, "보정값", 10, 1)
        try FileManager.default.createDirectory(at: right.appendingPathComponent("보정값"), withIntermediateDirectories: true)
    }
}
