import AppKit
import DachsniffCore

// MARK: - tab-drag 시나리오의 가짜 끌기
//
// 놓는 쪽은 실제 끌기와 같은 메서드(`draggingEntered`·`performDragOperation`·`draggingEnded`)를 부르고,
// 받는 곳 없이 끝난 끌기는 `TabDragSession.end`(끌기 출발점이 끝날 때 부르는 입구)를 부른다.

extension DebugTabDragScenario {
    /// 탭을 `targetName` 탭이 든 칸의 내용 영역 `zone`에 끌어 온다. `perform`이면 놓는다.
    func contentDrop(_ name: String, onPaneOf targetName: String, zone: PaneDropZone, perform: Bool = true) {
        guard let (content, drag) = contentDrag(name, onPaneOf: targetName, zone: zone) else { return }
        let operation = content.draggingEntered(drag)
        DebugSnapshot.log("  내용 \(zone.rawValue) 검사: \(Self.describe(operation)), \(overlayState(content))")
        guard perform else { return }
        guard !operation.isEmpty else {
            content.draggingExited(drag)
            return
        }
        let accepted = content.performDragOperation(drag)
        content.draggingEnded(drag)
        DebugSnapshot.log("  내용 받기: \(accepted), 놓은 뒤 \(overlayState(content))")
    }

    /// 끌기가 이미 들어와 있는 내용 영역 안에서 다른 자리로 옮겨 간다.
    func hover(_ name: String, onPaneOf targetName: String, zone: PaneDropZone) {
        guard let (content, drag) = contentDrag(name, onPaneOf: targetName, zone: zone) else { return }
        let operation = content.draggingUpdated(drag)
        DebugSnapshot.log("  내용 \(zone.rawValue)로 옮김: \(Self.describe(operation)), \(overlayState(content))")
    }

    /// 탭을 `controller`에서 `targetName` 탭이 든 칸의 탭 막대 `index` 자리(탭 사이 위치, 끝을 넘으면 맨 끝)에 놓는다.
    func tabBarDrop(_ name: String, ontoPaneOf targetName: String, in controller: BrowserWindowController, index: Int) {
        guard let item = controller.paneArea.tabItemView(forTab: tabID(targetName)), let bar = item.superview as? TabBarView,
              let source = owner(ofTab: tabID(name))?.paneArea.tabItemView(forTab: tabID(name)) else {
            DebugSnapshot.log("  탭 막대·탭 없음")
            return
        }
        let items = bar.itemViews
        let x = index < items.count ? items[index].frame.minX + 2 : (items.last?.frame.maxX ?? 0) - 2
        let location = bar.convert(NSPoint(x: x, y: bar.bounds.midY), to: nil)
        let drag = DebugDraggingInfo(tabID: tabID(name), location: location, source: source, window: controller.window)
        let operation = bar.draggingEntered(drag)
        DebugSnapshot.log("  \(label(controller)) 탭 막대 검사: \(Self.describe(operation)), 표시 \(bar.dropIndicator.isHidden ? "숨김" : "보임")")
        guard !operation.isEmpty else {
            bar.draggingExited(drag)
            return
        }
        let accepted = bar.performDragOperation(drag)
        bar.draggingEnded(drag)
        DebugSnapshot.log("  탭 막대 받기: \(accepted)")
    }

    /// 받는 곳 없이 화면 좌표 `point`에서 끝난 끌기. 탭 안 (40, 12)를 잡았던 것으로 한다.
    func endDrag(_ name: String, at point: NSPoint) {
        DebugSnapshot.log("  끝난 곳 (\(Int(point.x)), \(Int(point.y))), 탐색 창 위: \(coordinator.isOverBrowserWindow(point))")
        TabDragSession.begin(grabOffset: NSPoint(x: 40, y: 12))
        // 취소 판정은 실제 마우스 단추 상태를 읽으므로 넘기지 않는다(시나리오 도중 사용자가 누르고 있을 수 있다).
        TabDragSession.end(tabID: tabID(name), at: point, operation: [], cancelled: false)
    }

    /// 주 화면에서 어느 탐색 창에도 들지 않는 점.
    func outsidePoint(preferringLeft: Bool) -> NSPoint {
        guard let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return NSPoint(x: -10_000, y: -10_000) }
        // 가장자리에서 조금 떨어뜨려, 탭이 커서 아래에 오도록 놓을 자리가 화면 안에 남게 한다.
        let left = [NSPoint(x: visible.minX + 300, y: visible.maxY - 60), NSPoint(x: visible.minX + 300, y: visible.minY + 300)]
        let right = [NSPoint(x: visible.maxX - 300, y: visible.minY + 300), NSPoint(x: visible.maxX - 300, y: visible.maxY - 60)]
        let bottom = [NSPoint(x: visible.midX, y: visible.minY + 10)]
        let candidates = (preferringLeft ? left + right : right + left) + bottom
        return candidates.first { !coordinator.isOverBrowserWindow($0) } ?? NSPoint(x: visible.minX - 200, y: visible.midY)
    }

    /// 떼어 낸 창의 탭이 커서 아래에 왔는지(화면 가장자리면 창을 화면 안으로 맞춰 비켜날 수 있다).
    func logCursor(_ point: NSPoint, tab name: String, in controller: BrowserWindowController) {
        guard let window = controller.window, let item = controller.paneArea.tabItemView(forTab: tabID(name)) else { return }
        let rect = window.convertToScreen(item.convert(item.bounds, to: nil))
        let under = rect.contains(point) ? "예" : "아니오(화면 안으로 맞춤)"
        DebugSnapshot.log("  \(label(controller)) 탭 위치 (\(Int(rect.minX)), \(Int(rect.minY))) \(Int(rect.width))x\(Int(rect.height)), 커서 아래: \(under), 탭 안 잡은 자리와의 차이 (\(Int(point.x - rect.minX - 40)), \(Int(rect.maxY - 12 - point.y)))")
    }

    func logMenu(_ menu: NSMenu) {
        let items = menu.items.filter { !$0.isSeparatorItem }.map { "\($0.title)(\($0.isEnabled ? "켜짐" : "꺼짐"))" }
        DebugSnapshot.log("  메뉴: \(items.joined(separator: ", "))")
    }

    // MARK: - 내부

    private func contentDrag(_ name: String, onPaneOf targetName: String, zone: PaneDropZone) -> (PaneContentDropView, DebugDraggingInfo)? {
        guard let destination = owner(ofTab: tabID(targetName)), let paneID = pane(ofTab: tabID(targetName)),
              let content = destination.paneArea.contentDropView(forPane: paneID),
              let source = owner(ofTab: tabID(name))?.paneArea.tabItemView(forTab: tabID(name)) else {
            DebugSnapshot.log("  칸·탭 없음")
            return nil
        }
        let fraction: (CGFloat, CGFloat)
        switch zone {
        case .center: fraction = (0.5, 0.5)
        case .left: fraction = (0.1, 0.5)
        case .right: fraction = (0.9, 0.5)
        case .top: fraction = (0.5, 0.1)
        case .bottom: fraction = (0.5, 0.9)
        }
        let point = NSPoint(x: content.bounds.width * fraction.0, y: content.bounds.height * fraction.1)
        let location = content.convert(point, to: nil)
        return (content, DebugDraggingInfo(tabID: tabID(name), location: location, source: source, window: destination.window))
    }

    private func overlayState(_ content: PaneContentDropView) -> String {
        let overlay = content.overlay
        guard overlay.isShowing else { return "표시 없음" }
        let frame = overlay.targetRect
        let moving = overlay.frame == frame ? "" : " (미끄러지는 중)"
        return "표시 (\(Int(frame.minX)), \(Int(frame.minY))) \(Int(frame.width))x\(Int(frame.height))\(moving) / 영역 \(Int(content.bounds.width))x\(Int(content.bounds.height))"
    }
}
