import AppKit
import DachsniffCore

/// 용량 변화 창의 개발용 스냅샷. `DACHSNIFF_SNAPSHOT_SCENARIO=folder-size-changes`일 때 쓴다.
///
/// 먼저 색인도 기록 파일도 쓰지 않고, 지어낸 크기로 창의 상태를 하나씩 보이며 `출력-상태.png`로 저장한다.
/// 실제 창처럼 `FolderSizeChangeReport.compute`가 만든 줄을 보인다.
/// 그다음 임시 폴더를 색인해 실제 창을 열고(`-real`), 표에서 고른 폴더를 탐색 창에서 연다(`-opened`).
enum FolderSizeChangesSnapshot {
    static var isRequested: Bool {
        DebugSnapshot.isActive && ProcessInfo.processInfo.environment["DACHSNIFF_SNAPSHOT_SCENARIO"] == "folder-size-changes"
    }

    /// 실행하는 동안 잡아 두는 창.
    private static var retained: NSWindow?

    static func run(to url: URL, coordinator: WorkspaceCoordinator) {
        let content = FolderSizeChangesViewController()
        let window = FolderSizeChangesWindowController.makeWindow(content)
        retained = window
        window.orderFront(nil)
        let states = states()
        show(states, in: content, window: window) {
            // 가장 작은 창에서도 글이 잘리지 않는지 본다.
            window.setContentSize(window.contentMinSize)
            let small = states.filter { ["off", "unsaved", "changes"].contains($0.name) }.map { (name: $0.name + "-small", content: $0.content) }
            show(small, in: content, window: window) {
                let written = DebugSnapshot.write(window, to: url)
                window.close()
                openRealWindow(coordinator: coordinator) { DebugSnapshot.quit(written && $0 ? 0 : 1) }
            }
        }
    }

    // MARK: - 실제 창

    private static func openRealWindow(coordinator: WorkspaceCoordinator, then finish: @escaping (Bool) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-sizes-snapshot-\(UUID().uuidString)", isDirectory: true)
        DebugSnapshot.atExit { try? FileManager.default.removeItem(at: root) }
        let index: SearchIndexService
        do {
            for (name, megabytes) in [("영상", 60), ("문서", 5)] {
                let folder = root.appendingPathComponent(name, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data(repeating: 1, count: megabytes * 1_000_000).write(to: folder.appendingPathComponent("원본"))
            }
            // 엔진이 만들어질 때 루트의 실제 경로를 읽으므로 폴더를 만든 뒤에 만든다.
            index = SearchIndexService(roots: [root.path])
            let path = SearchIndexService.canonicalPath(root)
            try FolderSizeHistoryStore(directory: FolderSizeHistoryService.directory).save(FolderSizeSample(
                date: Date(timeIntervalSinceNow: -7 * 86_400), coverage: index.engine.configuration.coverage,
                folders: [(path, 15_000_000), (path + "/영상", 10_000_000), (path + "/문서", 5_000_000)]))
        } catch {
            DebugSnapshot.log("임시 폴더를 만들 수 없습니다: \(error)")
            return finish(false)
        }
        coordinator.open(WorkspaceState(windows: [WindowState(layout: PaneLayout(url: root))]), bringToFront: false)
        let presenter = FolderSizeChangesPresenter(history: FolderSizeHistoryService(index: index), coordinator: coordinator)
        presenter.show()
        guard let browser = coordinator.controllers.first, let changes = presenter.window else { return finish(false) }
        let table = changes.content.table
        wait(until: { !table.rows.isEmpty }) { isReady in
            DebugSnapshot.log("변한 폴더: \(table.rows.map { "\(($0.path as NSString).lastPathComponent) \(FolderSizeHistoryText.change($0.change))" })")
            table.tableView.selectRowIndexes([0], byExtendingSelection: false)
            DebugSnapshot.capture(changes.window, name: "real")
            changes.content.openButton.performClick(nil)
            wait(until: { browser.activeBrowser?.currentURL.lastPathComponent == "영상" }) { isOpened in
                DebugSnapshot.capture(browser.window, name: "opened")
                changes.close()
                wait(until: { !index.isRunning }) { isReleased in
                    DebugSnapshot.log("비교 \(isReady), 열기 \(isOpened), 닫은 뒤 색인 내림 \(isReleased)")
                    withExtendedLifetime(presenter) { finish(isReady && isOpened && isReleased) }
                }
            }
        }
    }

    /// `done`이 될 때까지(길어도 10초) 기다린 뒤 됐는지를 준다.
    private static func wait(until done: @escaping () -> Bool, tries: Int = 50, then action: @escaping (Bool) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if done() || tries == 0 { action(done()) } else { wait(until: done, tries: tries - 1, then: action) }
        }
    }

    // MARK: - 상태마다 찍기

    private static func show(
        _ states: [(name: String, content: FolderSizeChangesContent)], in controller: FolderSizeChangesViewController, window: NSWindow,
        then finish: @escaping () -> Void
    ) {
        guard let state = states.first else { return finish() }
        controller.show(state.content)
        // 이름과 아이콘이 읽힐 시간을 준다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            // 이 Mac에도 있는 폴더(문서)를 골라 단추가 켜진 모습을 본다.
            if state.name == "changes" { controller.table.tableView.selectRowIndexes([6], byExtendingSelection: false) }
            DebugSnapshot.capture(window, name: state.name)
            show(Array(states.dropFirst()), in: controller, window: window, then: finish)
        }
    }

    // MARK: - 지어낸 기록

    private static func states() -> [(name: String, content: FolderSizeChangesContent)] {
        let today = CalendarDay(Date())
        func content(_ state: FolderSizeChangesContent.State, recording: Bool = true) -> FolderSizeChangesContent {
            FolderSizeChangesContent(state: state, today: today, isRecording: recording)
        }
        var changes = content(.changes(report(growth: 1)))
        changes.entries = [1, 2, 3, 4, 5, 6, 7, 14, 21].map {
            .init(day: CalendarDay(Date(timeIntervalSinceNow: Double(-$0) * 86_400)), coverage: "c")
        }
        changes.selected = changes.entries[6]
        var unsaved = changes
        unsaved.saveError = "디스크에 공간이 부족하여 파일을 저장할 수 없습니다."
        var quiet = changes
        quiet.state = .changes(report(growth: 0))
        return [
            ("off", content(.off, recording: false)),
            ("preparing", content(.preparing("색인 중… 1,234,567개"))),
            ("first-day", content(.firstDay)),
            ("incomparable", content(.incomparable)),
            ("failed", content(.failed("디스크에 공간이 부족하여 파일을 저장할 수 없습니다."))),
            ("quiet", quiet),
            ("unsaved", unsaved),
            ("changes", changes),
        ]
    }

    /// 폴더(홈은 `~`)와 일주일 전 크기, 그 뒤의 변화(MB).
    private static let folders: [(path: String, before: Int64, change: Int64)] = [
        ("~/Library/Developer/Xcode/DerivedData", 9_400, 18_300), ("~/Movies/여행 2026", 0, 11_200),
        ("~/Library/Containers/com.docker.docker", 31_000, 4_100), ("~/Library/Developer", 6_200, 640),
        ("~/Pictures/사진 보관함.photoslibrary", 48_000, 1_900), ("~/.ollama", 12_000, 0), ("/Applications/Xcode.app", 14_200, 310),
        ("~/Library/Caches/Google", 2_900, -1_700), ("~/Downloads", 21_000, -6_900), ("~/Documents", 8_300, 42),
        ("~/Movies/지운 영상", 3_200, -3_200),
        ("/private/var/db", 5_200, 12), ("/opt/homebrew/Cellar", 4_800, 17),
    ]

    private static func report(growth: Int64) -> FolderSizeChangeReport {
        func sample(daysAgo: Double, growth: Int64, availableBytes: Int64) -> FolderSizeSample {
            var totals: [String: Int64] = ["/": 0]
            for folder in folders {
                let size = (folder.before + folder.change * growth) * 1_000_000
                var path = folder.path.replacingOccurrences(of: "~", with: NSHomeDirectory())
                while path != "/" {
                    totals[path, default: 0] += size
                    path = (path as NSString).deletingLastPathComponent
                }
                totals["/", default: 0] += size
            }
            return FolderSizeSample(
                date: Date(timeIntervalSinceNow: -daysAgo * 86_400), coverage: "c", availableBytes: availableBytes,
                folders: totals.filter { $0.value >= FolderSizeSample.minimumSize }.map { ($0.key, $0.value) })
        }
        return FolderSizeChangeReport.compute(
            from: sample(daysAgo: 7, growth: 0, availableBytes: 212_300_000_000),
            to: sample(daysAgo: 0, growth: growth, availableBytes: growth == 0 ? 212_100_000_000 : 184_100_000_000),
            home: NSHomeDirectory(), isPackage: { $0.hasSuffix(".app") || $0.hasSuffix(".photoslibrary") }
        ) ?? FolderSizeChangeReport(pastDate: Date(), currentDate: Date(), totalChange: 0, rows: [])
    }
}
