import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 용량 변화 창의 추이.
extension BrowsingUITests {
    @Test func theTrendFollowsTheSelectedFolder() async throws {
        let fixture = try folderSizeFixture(["영상": 60, "그대로": 30])
        defer { fixture.remove() }
        try fixture.record(daysAgo: 20, ["그대로": 30])
        try fixture.record(daysAgo: 7, ["영상": 10, "그대로": 30])
        try fixture.record(daysAgo: 3, ["영상": 900], coverage: "other")
        let (controller, model) = changesWindow(fixture)
        let content = controller.content, trend = content.trend
        #expect(trend.isHidden)
        // 표가 먼저 나오고 추이는 그 뒤에 온다.
        var trendsWithFirstRows: Int?
        let show = model.onChange
        model.onChange = {
            if case .changes = $0.state, trendsWithFirstRows == nil { trendsWithFirstRows = $0.trends.count }
            show?($0)
        }
        model.refresh()
        await wait(10) { !trend.isHidden }
        #expect(trendsWithFirstRows == 0)

        func megabytes() -> [Int] {
            (trend.content?.trend.points ?? []).map { Int((Double($0.size) / 1_000_000).rounded()) }
        }
        #expect(trend.title.stringValue == "전체 크기 추이" && megabytes() == [30, 40, 90])
        #expect(trend.content?.comparedDay == model.content.selected?.day)
        #expect(trend.plot.accessibilityLabel() == "전체 크기 추이")
        #expect((trend.plot.accessibilityValue() as? String)?.hasPrefix("기록 3개") == true)

        // 고르는 것만으로는 다시 읽지 않는다.
        var changes = 0
        model.onChange = {
            changes += 1
            show?($0)
        }
        content.table.tableView.selectRowIndexes([0], byExtendingSelection: false)
        #expect(trend.title.stringValue == "영상 크기 추이" && megabytes() == [0, 10, 60])
        // 단추나 Esc로 전체의 추이로 돌아간다.
        #expect(!trend.everythingButton.isHidden)
        trend.everythingButton.performClick(nil)
        #expect(trend.title.stringValue == "전체 크기 추이" && trend.everythingButton.isHidden)
        content.table.tableView.selectRowIndexes([0], byExtendingSelection: false)
        let window = try #require(controller.window)
        content.table.tableView.keyDown(with: key("\u{1b}", code: 53, in: window))
        #expect(trend.title.stringValue == "전체 크기 추이" && content.table.selectedRow == nil)
        #expect(!content.handleTableKey(key("\u{1b}", code: 53, in: window)))
        await pause(0.2)
        #expect(changes == 0)

        // 마우스에서 가장 가까운 기록을 읽어 준다.
        controller.window?.layoutIfNeeded()
        let usual = trend.readout.stringValue
        trend.plot.hover(at: 0)
        #expect(trend.plot.hovered == trend.content?.trend.points.first)
        #expect(trend.readout.stringValue.contains("(20일 전)") && trend.readout.stringValue != usual)
        trend.plot.hover(at: trend.plot.bounds.width)
        #expect(trend.plot.hovered == trend.content?.trend.points.last)
        #expect(trend.readout.stringValue.hasSuffix(" · 직전 기록보다 +\(BrowserStatusText.bytes(50_000_000))"))
        trend.plot.hover(at: nil)
        #expect(trend.plot.hovered == nil && trend.readout.stringValue == usual)

        // 다른 날과 비교해도 추이는 그대로이고 표시만 옮긴다.
        content.dayPopup.selectItem(at: 1)
        content.dayPopup.sendAction(content.dayPopup.action, to: content.dayPopup.target)
        await wait { trend.content?.comparedDay == model.content.entries.last?.day }
        #expect(!trend.isHidden && trend.content?.comparedDay == model.content.entries.last?.day)

        // 그래프에서 누른 날과 비교한다. 오늘과 이미 비교하는 날은 그대로 둔다.
        func click(_ x: CGFloat) {
            let point = trend.plot.convert(NSPoint(x: x, y: 30), to: nil)
            trend.plot.mouseDown(with: NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        let weekAgo = try #require(model.content.entries.first)
        var picked: [FolderSizeHistoryStore.Entry] = []
        let select = content.onSelectDay
        content.onSelectDay = {
            picked.append($0)
            select?($0)
        }
        click(0)
        click(trend.plot.bounds.width)
        #expect(picked.isEmpty)
        let points = try #require(trend.content?.trend.points)
        let middle = stride(from: CGFloat(0), to: trend.plot.bounds.width, by: 4).first {
            trend.plot.hover(at: $0)
            return trend.plot.hovered == points[1]
        }
        click(try #require(middle))
        #expect(picked == [weekAgo])
        await wait { trend.content?.comparedDay == weekAgo.day }
        #expect(content.dayPopup.indexOfSelectedItem == 0)

        controller.close()
        #expect(trend.isHidden && model.content.trends.isEmpty)
    }

    /// 읽는 사이에 창을 닫거나 다시 비교하면 늦게 온 것을 쓰지 않는다.
    @Test func lateTrendsAreDropped() async throws {
        let fixture = try folderSizeFixture(["영상": 60])
        defer { fixture.remove() }
        try fixture.record(daysAgo: 1, ["영상": 10])
        let (controller, model) = changesWindow(fixture)
        let show = model.onChange
        // 표가 나오자마자 닫는다.
        var closed = false
        model.onChange = {
            show?($0)
            guard case .changes = $0.state, !closed else { return }
            DispatchQueue.main.async {
                controller.close()
                closed = true
            }
        }
        model.refresh()
        await wait(10) { closed }
        #expect(closed)
        await pause(0.4)
        #expect(model.content.trends.isEmpty && controller.content.trend.isHidden)

        var arrived: [String] = []
        let current = FolderSizeSample(date: Date(), coverage: fixture.coverage, folders: [(fixture.path, 5_000_000)])
        var loading: Observation? = fixture.history.loadTrends(of: [.everything], to: current) { _ in arrived.append("앞") }
        loading = fixture.history.loadTrends(of: [.everything], to: current) { _ in arrived.append("뒤") }
        await wait { !arrived.isEmpty }
        await pause(0.1)
        #expect(arrived == ["뒤"])
        withExtendedLifetime(loading) {}
    }

    /// 선을 그을 수 없으면 자리도 차지하지 않는다.
    @Test func theTrendNeedsTwoPoints() {
        let controller = FolderSizeChangesViewController()
        let today = CalendarDay(Date())
        let row = FolderSizeChangeReport.Row(path: "/tmp/dachsniff-ui-none/가", change: 90_000_000, currentSize: nil)
        var content = FolderSizeChangesContent(today: today)
        content.state = .changes(.init(pastDate: Date(), currentDate: Date(), totalChange: 90_000_000, rows: [row]))
        controller.show(content)
        #expect(controller.trend.isHidden && !controller.table.isHidden)
        let point = { FolderSizeTrend.Point(day: today.adding(days: $0), size: 50_000_000) }
        content.trends = [.everything: .init(points: [point(-1), point(0)]), row.trendSubject: .init(points: [point(0)])]
        controller.show(content)
        #expect(!controller.trend.isHidden)
        controller.table.tableView.selectRowIndexes([0], byExtendingSelection: false)
        #expect(controller.trend.isHidden)
        // 아직 읽지 못한 폴더면 그동안 전체를 보인다.
        content.trends[row.trendSubject] = nil
        controller.show(content)
        #expect(controller.trend.title.stringValue == "전체 크기 추이" && !controller.trend.isHidden)
        content.state = .firstDay
        controller.show(content)
        #expect(controller.trend.isHidden)
    }

    @Test func theSizeListHasAContextMenu() throws {
        let controller = FolderSizeChangesViewController(), folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let missing = folder.path + "/없는 폴더"
        func row(_ path: String, isPackage: Bool = false) -> FolderSizeChangeReport.Row {
            .init(path: path, change: 90_000_000, currentSize: 90_000_000, isPackage: isPackage)
        }
        var content = FolderSizeChangesContent(today: CalendarDay(Date()))
        content.state = .changes(.init(pastDate: Date(), currentDate: Date(), totalChange: 90_000_000, rows: [row(folder.path)]))
        controller.show(content)
        var opened: [String] = [], revealed: [String] = []
        controller.onOpenFolder = { opened.append($0.path) }
        controller.onReveal = { revealed.append($0.path) }
        func titles(_ row: FolderSizeChangeReport.Row) -> [String] {
            controller.contextMenuItems(for: row).filter { !$0.isSeparatorItem }.map(\.title)
        }
        #expect(titles(row(folder.path)) == ["열기", "상위 폴더에서 보기", "정보 가져오기", "경로 복사"])
        #expect(titles(row(folder.path, isPackage: true)) == ["상위 폴더에서 보기", "정보 가져오기", "경로 복사"])
        for item in controller.contextMenuItems(for: row(folder.path)).prefix(2) {
            _ = item.action.map { NSApplication.shared.sendAction($0, to: item.target, from: item) }
        }
        #expect(opened == [folder.path] && revealed == [folder.path])
        let copy = try #require(controller.contextMenuItems(for: row(missing)).last)
        _ = copy.action.map { NSApplication.shared.sendAction($0, to: copy.target, from: copy) }
        #expect(DebugSnapshot.pasteboard.string(forType: .string) == missing)

        let reload = NSMenuItem(title: "", action: #selector(FolderSizeChangesViewController.copyPath(_:)), keyEquivalent: "")
        #expect(!controller.validateMenuItem(reload))
        controller.table.tableView.selectRowIndexes([0], byExtendingSelection: false)
        #expect(controller.validateMenuItem(reload))
        controller.copyPath(nil)
        #expect(DebugSnapshot.pasteboard.string(forType: .string) == folder.path)
        var refreshed = 0
        controller.onRefresh = { refreshed += 1 }
        controller.reloadDirectory(nil)
        #expect(refreshed == 1)
    }
}
