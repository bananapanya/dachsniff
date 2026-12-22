import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 하루 한 번의 폴더 크기 기록과 용량 변화 창.
extension BrowsingUITests {
    // MARK: - 기록

    /// 기록과 창을 시험할 폴더 하나와 그 색인.
    struct FolderSizeFixture {
        let folder: URL
        let index: SearchIndexService
        let store: FolderSizeHistoryStore
        let history: FolderSizeHistoryService
        /// 시험용 설정. 이름만 주면 사용자의 환경설정 폴더에 생기므로 임시 폴더의 경로를 준다.
        let suite: String
        var path: String { SearchIndexService.canonicalPath(folder) }
        var coverage: String { index.engine.configuration.coverage }

        func entries() -> [FolderSizeHistoryStore.Entry] { store.entries(now: Date()) }

        /// `days`일 전 기록. 폴더 이름과 그때의 크기(MB).
        func record(daysAgo days: Double, _ megabytes: [String: Int64], coverage: String? = nil) throws {
            let total = megabytes.values.reduce(0, +)
            try store.save(FolderSizeSample(
                date: Date(timeIntervalSinceNow: -days * 86_400), coverage: coverage ?? self.coverage, availableBytes: 500_000_000_000,
                folders: [(path, total * 1_000_000)] + megabytes.map { (path + "/" + $0.key, $0.value * 1_000_000) }))
        }

        func remove() {
            index.stop()
            UserDefaults.standard.removePersistentDomain(forName: suite)
            for path in [folder.path, folder.path + ".history", suite + ".plist"] { try? FileManager.default.removeItem(atPath: path) }
        }
    }

    /// `folders`(이름과 MB)를 실제로 만든다.
    func folderSizeFixture(_ folders: [String: Int] = [:], enabled: Bool = false) throws -> FolderSizeFixture {
        let folder = try temporaryFolder(["a.txt"])
        for (name, megabytes) in folders {
            let url = folder.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(repeating: 1, count: megabytes * 1_000_000).write(to: url.appendingPathComponent("data"))
        }
        let index = SearchIndexService(roots: [folder.path])
        let store = FolderSizeHistoryStore(directory: folder.appendingPathExtension("history"))
        let suite = folder.path + ".defaults"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(enabled, forKey: FolderSizeHistoryService.enabledKey)
        return FolderSizeFixture(
            folder: folder, index: index, store: store,
            history: FolderSizeHistoryService(index: index, store: store, defaults: defaults), suite: suite)
    }

    @Test func nothingIsRecordedOrIndexedUntilTheUserTurnsItOn() async throws {
        let fixture = try folderSizeFixture(["큰 폴더": 2])
        defer { fixture.remove() }
        #expect(!fixture.history.isEnabled)
        fixture.history.start()
        fixture.history.recordIfNeeded()
        await pause(0.2)
        #expect(!fixture.index.isRunning && fixture.entries().isEmpty)

        fixture.history.isEnabled = true
        await wait(10) { !fixture.entries().isEmpty && !fixture.index.isRunning }
        let entry = try #require(fixture.entries().first)
        #expect(entry.day == CalendarDay(Date()) && entry.coverage == fixture.coverage)
        #expect(fixture.store.sample(for: entry)?.paths == [fixture.path, fixture.path + "/큰 폴더"])
        #expect(!fixture.index.isRunning)

        // 오늘 것이 있으면 색인을 다시 켜지 않는다.
        await wait { fixture.index.status.state == .idle }
        var states: [QuickSearchEngine.State] = []
        let observation = fixture.index.observeStatus { states.append($0.state) }
        fixture.history.recordIfNeeded()
        await pause(0.3)
        #expect(states == [.idle])
        observation.cancel()
    }

    @Test func turningRecordingOffStopsTheIndex() async throws {
        let fixture = try folderSizeFixture()
        defer { fixture.remove() }
        // 작은 폴더는 금방 기록된다. 색인이 켜졌다는 첫 알림에서 바로 꺼야 바쁜 Mac에서도 기록보다 늦지 않는다.
        var wasRunning = false
        let observation = fixture.index.observeStatus { _ in
            guard fixture.index.isRunning else { return }
            wasRunning = true
            fixture.history.isEnabled = false
        }
        fixture.history.isEnabled = true
        await wait { wasRunning }
        observation.cancel()
        #expect(wasRunning && !fixture.history.isEnabled && !fixture.index.isRunning)
        await pause(0.3)
        #expect(fixture.entries().isEmpty)
    }

    /// 앱을 켜 둔 채 날이 바뀌면 아무것도 하지 않아도 그날의 기록이 생기고, 그때만 색인이 켜진다.
    @Test func everyDayIsRecordedWhileTheAppStaysOpen() async throws {
        let fixture = try folderSizeFixture(enabled: true)
        defer { fixture.remove() }
        var today = Date(timeIntervalSinceNow: -2 * 86_400)
        let history = FolderSizeHistoryService(
            index: fixture.index, store: fixture.store, defaults: try #require(UserDefaults(suiteName: fixture.suite)),
            now: { today }, launchDelay: 0.05, checkInterval: 0.1)
        history.start()
        for count in 1...3 {
            await wait(10) { fixture.entries().count == count && !fixture.index.isRunning }
            #expect(fixture.entries().map(\.day).last == CalendarDay(today))
            // 같은 날에는 확인만 한다.
            await pause(0.3)
            #expect(fixture.entries().count == count && !fixture.index.isRunning)
            today.addTimeInterval(86_400)
        }
    }

    @Test func aRecordThatCannotBeSavedIsReported() async throws {
        let fixture = try folderSizeFixture()
        defer { fixture.remove() }
        // 기록 폴더 자리에 파일이 있어 만들 수 없다.
        try? FileManager.default.removeItem(at: fixture.folder.appendingPathExtension("history"))
        try Data().write(to: fixture.folder.appendingPathExtension("history"))
        var notified = 0
        let observation = fixture.history.observe { notified += 1 }
        fixture.history.isEnabled = true
        await wait(10) { fixture.history.saveError != nil }
        #expect(fixture.history.saveError != nil && notified > 0)
        #expect(!fixture.index.isRunning)
        observation.cancel()

        // 창에도 같은 이유가 보이고, 자리가 비면 다음 확인 때 기록한다.
        let model = FolderSizeChangesModel(history: fixture.history)
        defer { model.close() }
        model.refresh()
        await wait(10) { model.content.saveError != nil }
        #expect(model.content.saveError != nil && model.content.state == model.content.saveError.map { .failed($0) })
        try FileManager.default.removeItem(at: fixture.folder.appendingPathExtension("history"))
        await wait(10) {
            fixture.history.recordIfNeeded()
            return model.content.state == .firstDay
        }
        #expect(model.content.saveError == nil && fixture.entries().count == 1)
    }

    // MARK: - 창

    func changesWindow(_ fixture: FolderSizeFixture) -> (FolderSizeChangesWindowController, FolderSizeChangesModel) {
        let model = FolderSizeChangesModel(history: fixture.history)
        return (FolderSizeChangesWindowController(model: model), model)
    }

    @Test func theWindowExplainsRecordingBeforeItIsOn() async throws {
        let fixture = try folderSizeFixture()
        defer { fixture.remove() }
        let (controller, model) = changesWindow(fixture)
        defer { controller.close() }
        model.refresh()
        await pause(0.2)
        #expect(model.content.state == .off && !fixture.index.isRunning)
        #expect(!controller.content.startButton.isHidden && controller.content.table.isHidden)

        // 기본 단추라 Return으로도 시작한다. 숨은 "열기" 단추가 가로채지 않는다.
        let window = try #require(controller.window)
        #expect(window.performKeyEquivalent(with: key("\r", code: 36, in: window)))
        await wait(10) { model.content.state == .firstDay }
        #expect(model.content.state == .firstDay)
        #expect(controller.content.startButton.isHidden && controller.content.recordingCheckbox.state == .on)
        // 견줄 날이 없으면 창이 열려 있어도 색인을 들고 있지 않는다.
        #expect(!fixture.index.isRunning)
    }

    @Test func theWindowListsWhatGrewSinceTheChosenDay() async throws {
        let fixture = try folderSizeFixture(["영상": 60, "그대로": 30, "보관함.photoslibrary": 25])
        defer { fixture.remove() }
        try fixture.record(daysAgo: 7, ["영상": 10, "그대로": 30, "지운 폴더": 90])
        try fixture.record(daysAgo: 1, ["영상": 60, "그대로": 30, "보관함.photoslibrary": 25])
        let (controller, model) = changesWindow(fixture)
        let content = controller.content, table = content.table
        model.refresh()
        await wait(10) { !table.rows.isEmpty }
        #expect(model.content.selected?.day == model.content.entries.last?.day)
        #expect(model.content.entries.count == 2)
        #expect(table.rows.map { ($0.path as NSString).lastPathComponent } == ["영상", "보관함.photoslibrary", "지운 폴더"])
        #expect(table.rows.map { Int((Double($0.change) / 1_000_000).rounded()) } == [50, 25, -90])
        #expect(!table.isHidden && content.messageTitle.superview?.isHidden == true)
        #expect(controller.window?.firstResponder === table.tableView)
        let days = content.dayPopup.itemTitles
        #expect(days.count == 2 && days[0].hasSuffix("(어제)") && days[1].hasSuffix("(7일 전)"))
        #expect(content.dayPopup.indexOfSelectedItem == 1)
        // 기록이 꺼져 있어도 지난 기록과는 견준다.
        #expect(content.recordingCheckbox.state == .off && fixture.entries().count == 2)

        // 오늘 것을 저장하지 못했으면 비교는 그대로 두고 창 아래에 알린다.
        #expect(content.recordingError.isHidden)
        var unsaved = model.content
        unsaved.saveError = "디스크에 공간이 부족합니다."
        content.show(unsaved)
        #expect(!content.recordingError.isHidden && table.rows.count == 3)
        #expect(content.recordingError.stringValue == "오늘 기록하지 못했습니다. 디스크에 공간이 부족합니다.")
        content.show(model.content)

        // 머리글로 정렬하면 고른 폴더를 계속 고른다.
        table.tableView.selectRowIndexes([0], byExtendingSelection: false)
        table.tableView.sortDescriptors = [NSSortDescriptor(key: "change", ascending: true)]
        #expect(table.rows.first?.change ?? 0 < 0 && table.tableView.selectedRow == 2)

        // 폴더는 열고, 패키지는 상위 폴더에서 고르고, 지워진 폴더는 열지 않는다.
        var opened: [String] = [], revealed: [String] = []
        content.onOpenFolder = { opened.append($0.lastPathComponent) }
        content.onReveal = { revealed.append($0.lastPathComponent) }
        let window = try #require(controller.window)
        window.makeFirstResponder(table.tableView)
        window.sendEvent(key("\r", code: 36, in: window))
        #expect(opened == ["영상"])
        table.tableView.selectRowIndexes([1], byExtendingSelection: false)
        content.openButton.performClick(nil)
        #expect(revealed == ["보관함.photoslibrary"])
        table.tableView.selectRowIndexes([0], byExtendingSelection: false)
        await wait { !content.openButton.isEnabled }
        #expect(!content.openButton.isEnabled && !content.revealButton.isEnabled)

        // 다른 날을 고르면 그날부터의 변화를 보인다.
        content.dayPopup.selectItem(at: 0)
        content.dayPopup.sendAction(content.dayPopup.action, to: content.dayPopup.target)
        await wait { table.rows.isEmpty }
        #expect(table.rows.isEmpty && table.isHidden)

        #expect(fixture.index.isRunning)
        controller.close()
        await wait { !fixture.index.isRunning }
        #expect(!fixture.index.isRunning)
    }

    /// 창을 연 채 폴더를 지우고 돌아오면 줄어든 크기를 보인다.
    @Test func comingBackToTheWindowCountsAgain() async throws {
        let fixture = try folderSizeFixture(["영상": 60])
        defer { fixture.remove() }
        try fixture.record(daysAgo: 1, ["영상": 10])
        let (controller, model) = changesWindow(fixture)
        defer { controller.close() }
        model.refresh()
        await wait(10) { !controller.content.table.rows.isEmpty }
        try FileManager.default.removeItem(at: fixture.folder.appendingPathComponent("영상/data"))
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        #expect(controller.content.table.rows.count == 1)
        await wait(10) { controller.content.table.rows.isEmpty }
        #expect(controller.content.table.rows.isEmpty)
        if case .changes(let report) = model.content.state { #expect(report.totalChange < 0) } else { Issue.record("견준 결과가 없다") }
    }

    @Test func recordsOfAnotherRangeAreNotCompared() async throws {
        let fixture = try folderSizeFixture(["영상": 60], enabled: true)
        defer { fixture.remove() }
        try fixture.record(daysAgo: 7, ["영상": 10], coverage: "other")
        let (controller, model) = changesWindow(fixture)
        defer { controller.close() }
        model.refresh()
        await wait(10) { model.content.state == .incomparable }
        #expect(model.content.state == .incomparable && model.content.entries.isEmpty)
    }

    @Test func aBrokenRecordFallsBackToAnotherDay() async throws {
        let fixture = try folderSizeFixture(["영상": 60])
        defer { fixture.remove() }
        try fixture.record(daysAgo: 7, ["영상": 10])
        try fixture.record(daysAgo: 2, ["영상": 20])
        let broken = try #require(fixture.entries().first)
        try Data("깨진 파일".utf8).write(to: fixture.folder.appendingPathExtension("history")
            .appendingPathComponent("\(broken.day.name).\(broken.coverage).sizes"))
        let (controller, model) = changesWindow(fixture)
        defer { controller.close() }
        model.refresh()
        await wait(10) { !controller.content.table.rows.isEmpty }
        #expect(controller.content.table.rows.first.map { Int((Double($0.change) / 1_000_000).rounded()) } == 40)
        #expect(model.content.entries.count == 1)
    }

    /// 다시 셌더니 고른 폴더가 목록에서 빠졌으면, 같은 자리에 온 다른 폴더가 열리면 안 된다.
    @Test func theSelectionFollowsTheFolderNotTheRow() {
        let table = FolderSizeChangesTable()
        func row(_ name: String, _ megabytes: Int64) -> FolderSizeChangeReport.Row {
            .init(path: "/tmp/dachsniff-ui-none/\(name)", change: megabytes * 1_000_000, currentSize: nil)
        }
        table.show([row("가", 90), row("나", 80), row("다", 70)])
        table.tableView.selectRowIndexes([1], byExtendingSelection: false)
        table.show([row("다", 100), row("가", 90), row("나", 85)])
        #expect(table.selectedRow == row("나", 85))
        table.show([row("다", 100), row("가", 90), row("라", 50)])
        #expect(table.selectedRow == nil && table.tableView.selectedRow == -1)
    }

    @Test func theWindowMenuOpensFolderSizeChanges() throws {
        let menu = try #require(MainMenuBuilder().build().items.compactMap(\.submenu).first { $0.title == "윈도우" })
        let titles = menu.items.map(\.title)
        let progress = try #require(titles.firstIndex(of: "작업 진행 상황"))
        #expect(titles[progress + 1] == "용량 변화…")
        #expect(menu.items[progress + 1].action == #selector(AppDelegate.showFolderSizeChanges(_:)))
    }
}
