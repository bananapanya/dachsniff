import AppKit
import DachsniffCore

/// 용량 변화 창의 개발용 스냅샷. `DACHSNIFF_SNAPSHOT_SCENARIO=folder-size-changes`일 때 쓴다.
///
/// 먼저 색인 없이, 지어낸 1년치 크기로 창의 상태를 하나씩 보이며 `출력-상태.png`로 저장한다.
/// 실제 창처럼 `FolderSizeChangeReport.compute`가 만든 줄과 임시 폴더의 기록에서 읽은 추이를 보인다.
/// 그다음 임시 폴더를 색인해 실제 창을 열고(`-real`), 표에서 고른 폴더를 탐색 창에서 연다(`-opened`).
enum FolderSizeChangesSnapshot {
    static var isRequested: Bool {
        DebugSnapshot.isActive && ProcessInfo.processInfo.environment["DACHSNIFF_SNAPSHOT_SCENARIO"] == "folder-size-changes"
    }

    private struct State {
        var name: String
        var content: FolderSizeChangesContent
        /// 고를 줄.
        var row: Int?
        /// 추이에서 마우스를 올릴 가로 자리(0~1).
        var hover: CGFloat?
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
            let small = states.filter { ["off", "quiet", "unsaved", "changes", "changes-selected"].contains($0.name) }.map {
                State(name: $0.name + "-small", content: $0.content, row: $0.row)
            }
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
        _ states: [State], in controller: FolderSizeChangesViewController, window: NSWindow, then finish: @escaping () -> Void
    ) {
        guard let state = states.first else { return finish() }
        controller.show(state.content)
        let table = controller.table.tableView
        table.selectRowIndexes(state.row.map { [$0] } ?? [], byExtendingSelection: false)
        table.scrollRowToVisible(state.row ?? 0)
        // 이름과 아이콘이 읽힐 시간을 준다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let plot = controller.trend.plot
            plot.hover(at: state.hover.map { $0 * plot.bounds.width })
            DebugSnapshot.capture(window, name: state.name)
            plot.hover(at: nil)
            show(Array(states.dropFirst()), in: controller, window: window, then: finish)
        }
    }

    // MARK: - 지어낸 기록

    private static func states() -> [State] {
        let today = CalendarDay(Date())
        func content(_ state: FolderSizeChangesContent.State, recording: Bool = true) -> FolderSizeChangesContent {
            FolderSizeChangesContent(state: state, today: today, isRecording: recording)
        }
        func changes(growth: Int64) -> FolderSizeChangesContent {
            let (report, trends) = history(growth: growth)
            var changes = content(.changes(report))
            changes.entries = recordedAges.map { .init(day: today.adding(days: -$0), coverage: "c") }
            changes.selected = changes.entries[6]
            changes.trends = trends
            return changes
        }
        let grown = changes(growth: 1)
        var unsaved = grown
        unsaved.saveError = "디스크에 공간이 부족하여 파일을 저장할 수 없습니다."
        return [
            State(name: "off", content: content(.off, recording: false)),
            State(name: "preparing", content: content(.preparing("색인 중… 1,234,567개"))),
            State(name: "first-day", content: content(.firstDay)),
            State(name: "incomparable", content: content(.incomparable)),
            State(name: "failed", content: content(.failed("디스크에 공간이 부족하여 파일을 저장할 수 없습니다."))),
            State(name: "quiet", content: changes(growth: 0)),
            State(name: "unsaved", content: unsaved),
            State(name: "changes", content: grown),
            State(name: "changes-hover", content: grown, hover: 0.5),
            State(name: "changes-grown", content: grown, row: 0),
            // 이 Mac에도 있는 폴더(문서)를 골라 단추가 켜진 모습을 본다.
            State(name: "changes-selected", content: grown, row: 6),
        ]
    }

    /// 한 달은 날마다, 그 앞은 한 주에 하나씩.
    private static let recordedAges = Array(1...30) + Array(stride(from: 37, through: 365, by: 7))

    /// 폴더(홈은 `~`)와 일주일 전 크기, 그 뒤의 변화(MB).
    private static let folders: [(path: String, before: Int64, change: Int64)] = [
        ("~/Library/Developer/Xcode/DerivedData", 9_400, 18_300), ("~/Movies/여행 2026", 0, 11_200),
        ("~/Library/Containers/com.docker.docker", 31_000, 4_100), ("~/Library/Developer", 6_200, 640),
        ("~/Pictures/사진 보관함.photoslibrary", 48_000, 1_900), ("~/.ollama", 12_000, 0), ("/Applications/Xcode.app", 14_200, 310),
        ("~/Library/Caches/Google", 2_900, -1_700), ("~/Downloads", 21_000, -6_900), ("~/Documents", 8_300, 42),
        ("~/Movies/지운 영상", 3_200, -3_200),
        ("/private/var/db", 5_200, 12), ("/opt/homebrew/Cellar", 4_800, 17),
    ]

    /// 일주일 전과 지금을 비교한 결과와 1년 동안의 추이. `growth`가 0이면 일주일 동안 그대로다.
    private static func history(growth: Int64) -> (FolderSizeChangeReport, [FolderSizeTrend.Subject: FolderSizeTrend]) {
        /// 일주일 전까지는 1년에 걸쳐 천천히, 그 뒤로는 지금까지 빠르게 변한다.
        func megabytes(_ folder: (path: String, before: Int64, change: Int64), daysAgo: Int) -> Double {
            let slow = 1 - 0.35 * Double(max(0, daysAgo - 7)) / 358
            let wave = daysAgo > 7 ? 1 + 0.03 * sin(Double(daysAgo) / 9 + Double(folder.before)) : 1
            return Double(folder.before) * slow * wave + Double(folder.change * growth) * Double(max(0, 7 - daysAgo)) / 7
        }
        func sample(daysAgo: Int, availableBytes: Int64? = nil) -> FolderSizeSample {
            var totals: [String: Int64] = ["/": 0]
            for folder in folders {
                let size = Int64(megabytes(folder, daysAgo: daysAgo) * 1_000_000)
                var path = folder.path.replacingOccurrences(of: "~", with: NSHomeDirectory())
                while path != "/" {
                    totals[path, default: 0] += size
                    path = (path as NSString).deletingLastPathComponent
                }
                totals["/", default: 0] += size
            }
            return FolderSizeSample(
                date: Date(timeIntervalSinceNow: Double(-daysAgo) * 86_400), coverage: "c", availableBytes: availableBytes,
                folders: totals.filter { $0.value >= FolderSizeSample.minimumSize }.map { ($0.key, $0.value) })
        }
        let current = sample(daysAgo: 0, availableBytes: growth == 0 ? 212_100_000_000 : 184_100_000_000)
        let report = FolderSizeChangeReport.compute(
            from: sample(daysAgo: 7, availableBytes: 212_300_000_000), to: current,
            home: NSHomeDirectory(), isPackage: { $0.hasSuffix(".app") || $0.hasSuffix(".photoslibrary") }
        ) ?? FolderSizeChangeReport(pastDate: Date(), currentDate: Date(), totalChange: 0, rows: [])

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-trend-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FolderSizeHistoryStore(directory: directory)
        for age in recordedAges { try? store.save(sample(daysAgo: age)) }
        return (report, store.trends(of: [.everything] + report.rows.map(\.trendSubject), to: current) ?? [:])
    }
}
