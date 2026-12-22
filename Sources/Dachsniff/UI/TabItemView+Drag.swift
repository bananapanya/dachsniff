import AppKit
import DachsniffCore

// MARK: - 탭 끌기 시작과 끝
//
// 받는 곳: 탭 막대(`TabBarView+Drop`, 순서 바꾸기·다른 칸·다른 창), 칸의 내용 영역(`PaneContentDropView`, 분할·옮기기).
// 받는 곳 없이 탐색 창 밖에서 놓으면 새 창으로 떼어 낸다(`TabDragSession`).

extension TabItemView {
    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        onSelect?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        mouseDownPoint = nil
        beginTabDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
    }

    /// 끌기 정보가 이 앱의 탭 끌기면 그 탭 id. 어느 창의 탭인지는 받는 쪽이 따로 묻는다.
    static func draggedTabID(_ info: NSDraggingInfo) -> UUID? {
        guard info.draggingSource is TabItemView,
              let value = info.draggingPasteboard.string(forType: dragType) else { return nil }
        return UUID(uuidString: value)
    }

    private func beginTabDrag(with event: NSEvent) {
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(tabID.uuidString, forType: Self.dragType)
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        draggingItem.setDraggingFrame(bounds, contents: snapshotImage())
        Self.draggingItem = self
        // 탭 안에서 잡은 위치(왼쪽 위 기준). 떼어 낸 창을 놓을 때 그 탭의 같은 자리가 커서 아래에 오게 한다.
        TabDragSession.begin(grabOffset: convert(event.locationInWindow, from: nil))
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    private func snapshotImage() -> NSImage {
        let image = NSImage(size: bounds.size)
        if let bitmap = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: bitmap)
            image.addRepresentation(bitmap)
        }
        // 선택 바탕은 탭 막대에 있으므로 분리된 끌기 그림에만 별도로 그린다.
        let shape = tabPath
        return NSImage(size: image.size, flipped: true) { rect in
            Theme.surface.setFill()
            shape.fill()
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return true
        }
    }

    // MARK: - 문맥 메뉴

    /// 오른쪽 클릭 메뉴(탭 닫기, 새 창으로 옮기기, 분할해 옮기기 등). 내용은 창이 정한다.
    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenu
    }

    private var contextMenu: NSMenu? {
        (superview as? TabBarView)?.menuForTab?(tabID)
    }

    // MARK: - 손쉬운 사용

    override func accessibilityPerformPress() -> Bool {
        guard let onSelect else { return false }
        onSelect()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = contextMenu else { return false }
        return menu.popUp(positioning: nil, at: NSPoint(x: bounds.minX, y: bounds.maxY), in: self)
    }

    /// 닫기 단추는 마우스를 올려야 보이므로 따로 알린다.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [NSAccessibilityCustomAction(name: "탭 닫기") { [weak self] in
            guard let onClose = self?.onClose else { return false }
            onClose()
            return true
        }]
    }
}

// MARK: - NSDraggingSource

extension TabItemView: NSDraggingSource {
    /// 앱 밖으로도 금지 커서 없이 끌 수 있게 한다(창 밖에 놓으면 새 창).
    /// 끌기 클립보드에는 이 앱만 아는 형식만 있어 다른 앱은 받지 않는다.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .move
    }

    /// 탐색 창 밖에서는 놓아도 제자리로 미끄러져 돌아가지 않는다(그 자리에 새 창이 생긴다).
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        session.animatesToStartingPositionsOnCancelOrFail = TabDragSession.isOverBrowserWindow(screenPoint)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Self.draggingItem = nil
        TabDragSession.end(tabID: tabID, at: screenPoint, operation: operation, cancelled: TabDragSession.endedByCancel)
    }
}
