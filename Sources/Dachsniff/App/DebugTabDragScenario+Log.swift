import AppKit
import DachsniffCore

// MARK: - tab-drag 시나리오의 기록
//
// 창: "창 n"은 시나리오가 처음 본 순서의 번호다(닫혀도 다시 쓰지 않는다).
// 탭 표시: `[이름]`은 칸에서 선택된 탭, 뒤의 `=`는 처음 만든 탐색 화면 그대로, `+`는 새로 만든 화면, `·`는 아직 만들지 않음.
// 칸 앞의 `*`는 활성 칸.

extension DebugTabDragScenario {
    private static var windowLabels: [ObjectIdentifier: Int] = [:]

    func label(_ controller: BrowserWindowController) -> String {
        let key = ObjectIdentifier(controller)
        if let number = Self.windowLabels[key] { return "창 \(number)" }
        let number = Self.windowLabels.count + 1
        Self.windowLabels[key] = number
        return "창 \(number)"
    }

    /// 처음 배치의 탭마다 탐색 화면을 기억한다(한 번씩 보여 줘야 만들어진다).
    func recordBrowsers(of controller: BrowserWindowController) {
        for pane in controller.layout.panes {
            for tab in pane.tabs {
                tabs[Self.name(tab.url)] = tab.id
                if let browser = controller.paneArea.browser(forTab: tab.id) {
                    originalBrowsers[tab.id] = ObjectIdentifier(browser)
                }
            }
        }
    }

    func logWindows() {
        for controller in coordinator.controllers {
            logWindow(controller)
        }
    }

    func logWindow(_ controller: BrowserWindowController) {
        let layout = controller.layout
        let frame = controller.window?.frame ?? .zero
        let visible = controller.window?.isVisible == true ? "보임" : "안 보임"
        DebugSnapshot.log("  \(label(controller)): (\(Int(frame.minX)), \(Int(frame.minY))) \(Int(frame.width))x\(Int(frame.height)), \(visible), 탭 \(layout.tabCount)개, 배치 \(tree(layout.root, layout: layout))")
        for (index, pane) in layout.panes.enumerated() {
            let marker = pane.id == layout.activePaneID ? "*" : " "
            let tabs = pane.tabs.enumerated().map { offset, tab -> String in
                let name = Self.name(tab.url)
                let shown = offset == pane.selectedIndex ? "[\(name)]" : name
                return shown + browserMark(controller, tab.id)
            }
            DebugSnapshot.log("   \(marker)칸 \(index + 1): \(tabs.joined(separator: ", "))")
        }
    }

    /// 탐색 화면 표시와, 기억할 만한 상태(이력, 지금 폴더가 탭과 다름, 목록이 아닌 보기 방식).
    private func browserMark(_ controller: BrowserWindowController, _ tabID: UUID) -> String {
        guard let browser = controller.paneArea.browser(forTab: tabID) else { return "·" }
        var mark = originalBrowsers[tabID] == ObjectIdentifier(browser) ? "=" : "+"
        var notes: [String] = []
        if browser.history.canGoBack { notes.append("뒤로 가능") }
        if browser.viewSettings.mode != .list { notes.append("\(browser.viewSettings.mode.rawValue) 보기") }
        if browser.parent !== controller.paneArea { notes.append("부모 다름!") }
        if !notes.isEmpty { mark += "(\(notes.joined(separator: ", ")))" }
        return mark
    }

    /// 분할 트리 요약: 칸은 시각 순서 번호, 분할은 `좌우`/`위아래`와 비율.
    private func tree(_ node: PaneNode, layout: PaneLayout) -> String {
        switch node {
        case .pane(let pane):
            return "칸\((layout.panes.firstIndex { $0.id == pane.id } ?? -1) + 1)"
        case .split(let split):
            let axis = split.axis == .sideBySide ? "좌우" : "위아래"
            let fractions = split.fractions.map { String(format: "%.2f", $0) }.joined(separator: "/")
            return "\(axis)(\(fractions))[\(split.children.map { tree($0, layout: layout) }.joined(separator: ", "))]"
        }
    }

    /// 저장할 상태: 창 수, 탭 id가 창 사이에서 겹치지 않는지, JSON으로 저장하고 다시 읽어도 같은지.
    func logSavedState() {
        let state = coordinator.currentState
        let ids = state.windows.flatMap { $0.layout.panes.flatMap { $0.tabs.map(\.id) } }
        let unique = Set(ids).count == ids.count
        let roundTrip = (try? JSONEncoder().encode(state)).flatMap { try? JSONDecoder().decode(WorkspaceState.self, from: $0) }
        DebugSnapshot.log("  저장 상태: 창 \(state.windows.count)개, 탭 \(ids.count)개, id 겹침 \(unique ? "없음" : "있음!"), 다시 읽기 \(roundTrip == state ? "같음" : "다름!")")
        let restored = WorkspaceState.restored(from: roundTrip, fallbackURL: URL(fileURLWithPath: "/", isDirectory: true))
        DebugSnapshot.log("  복원: 창 \(restored.windows.count)개, 창별 탭 \(restored.windows.map { String($0.layout.tabCount) }.joined(separator: "/"))")
        let closed = coordinator.lastClosedWindow.map { "탭 \($0.layout.tabCount)개" } ?? "없음"
        DebugSnapshot.log("  마지막으로 닫은 창: \(closed)")
    }
}
