import AppKit

/// 탭 끌기가 받는 곳 없이 끝났을 때 처리할 곳. 모든 창을 아는 `WorkspaceCoordinator`가 맡는다.
protocol TabDragHandling: AnyObject {
    /// 화면 좌표가 이 앱의 탐색 창 위인지.
    func isOverBrowserWindow(_ screenPoint: NSPoint) -> Bool
    /// 받는 곳 없이 놓았다. 탐색 창 밖이면 탭을 새 창으로 떼어 낸다.
    /// `grabOffset`은 탭 안에서 잡은 위치(탭 왼쪽 위 기준, 아래로 y가 커진다).
    func tabDragEndedOutside(_ tabID: UUID, at screenPoint: NSPoint, grabOffset: NSPoint)
}

/// 지금 진행 중인 탭 끌기 하나의 정보. 끌기는 한 번에 하나뿐이라 정적으로 둔다.
enum TabDragSession {
    static weak var handler: TabDragHandling?
    private static var grabOffset = NSPoint.zero

    static func begin(grabOffset: NSPoint) {
        self.grabOffset = grabOffset
    }

    static func isOverBrowserWindow(_ screenPoint: NSPoint) -> Bool {
        handler?.isOverBrowserWindow(screenPoint) ?? true
    }

    /// 끌기가 끝났을 때(탭 뷰의 `NSDraggingSource`가 부른다). 놓은 곳이 받았으면(`operation`이 있으면) 할 일이 없고,
    /// Esc로 취소한 끌기(`cancelled`)도 떼어 내지 않는다.
    static func end(tabID: UUID, at screenPoint: NSPoint, operation: NSDragOperation, cancelled: Bool) {
        guard operation.isEmpty, !cancelled else { return }
        handler?.tabDragEndedOutside(tabID, at: screenPoint, grabOffset: grabOffset)
    }

    /// 방금 끝난 끌기를 Esc로 취소했는지. 취소하면 마우스 단추를 아직 누른 채로 끌기가 끝나고,
    /// 놓아서 끝났으면 단추는 이미 떼어져 있다. 끌기가 끝나는 순간에만 뜻이 있다.
    static var endedByCancel: Bool {
        if NSEvent.pressedMouseButtons & 1 != 0 { return true }
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return false }
        return event.keyCode == 53
    }
}
