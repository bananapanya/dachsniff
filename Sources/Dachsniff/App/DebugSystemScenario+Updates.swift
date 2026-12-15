#if DEBUG
import AppKit
import DachsniffCore

extension DebugSystemScenario {
    /// 임시 트리와 가짜 버전만 쓴다. 업데이트 확인·설치 명령은 보내지 않는다.
    func checkUpdateBadge() {
        guard let router = Self.router, let workspace = router.coordinator else { return }
        let updates = router.updates
        let version = "9.9.9"
        func buttons(in controller: BrowserWindowController) -> [UpdateBadgeButton] {
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            return controller.layout.panes.compactMap { pane in
                let tab = controller.paneArea.tabItemView(forTab: pane.selectedTab.id)
                return (tab?.superview as? TabBarView)?.updateButton
            }
        }
        func check(_ result: Bool, _ message: String) {
            DebugSnapshot.log("  \(result ? "확인" : "확인 실패") · \(message)")
        }
        updates.previewState(.checking)
        check(buttons(in: controller).isEmpty, "자동 확인 중에는 표시 없음")
        updates.previewState(.downloading(version))
        check(buttons(in: controller).first?.badge.title == "다운로드 중", "다운로드")
        check(buttons(in: controller).first?.toolTip == "Dachsniff \(version) · 눌러서 업데이트 화면 열기", "툴팁")
        capture("update-download")
        updates.previewState(.verifying(version))
        check(buttons(in: controller).first?.badge.title == "검증 중", "검증")
        updates.previewState(.ready(PreparedUpdate(version: version, app: Self.root.appendingPathComponent("가짜.app"))))
        check(buttons(in: controller).first?.badge.title == "\(version) 설치 준비됨", "설치 준비됨")
        capture("update-ready")
        let second = workspace.openNewWindow(at: Self.root)
        defer {
            second.close()
            updates.previewState(.idle)
        }
        check(buttons(in: second).count == 1, "나중에 연 창에도 표시")
        second.splitPaneRight(nil)
        second.splitPaneDown(nil)
        second.window?.setContentSize(NSSize(width: 680, height: 440))
        let corner = second.layout.topRightPaneID
        second.update { layout in
            for _ in 0..<3 { layout.addTab(url: Self.root, toPane: corner, selecting: false) }
        }
        let badges = buttons(in: second)
        guard let button = badges.first else { return check(false, "분할 창의 표시") }
        check(badges.count == 1 && !button.isHidden && button.imageOffset == 0, "좁은 분할 창의 기호 한 개")
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        check(second.paneArea.paneID(atWindowPoint: point) == nil, "표시를 눌러도 활성 칸 유지")
        capture("update-compact", window: second.window)
        button.performClick(nil)
        let panel = NSApp.windows.first { $0.isVisible && $0.title == "Dachsniff 업데이트" }
        check(panel != nil, "설치 옵션 열기")
        if let panel {
            capture("update-panel", window: panel)
            panel.orderOut(nil)
        }
        updates.previewState(.current(version))
        check(buttons(in: controller).isEmpty && buttons(in: second).isEmpty, "최신 버전이면 모든 창에서 숨김")
    }
}
#endif
