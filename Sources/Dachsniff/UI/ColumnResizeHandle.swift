import AppKit

/// 컬럼 오른쪽 끝의 구분선 겸 너비 조절 손잡이.
/// 끌면 너비를 바꾸고(Option을 누르고 끌면 모든 컬럼), 두 번 클릭하면 내용에 맞춘다.
final class ColumnResizeHandle: NSView {
    static let width: CGFloat = 7

    /// 끄는 동안 계속 불린다. 인자는 끌기 시작한 뒤 움직인 가로 거리와, 모든 컬럼에 적용할지.
    var onDrag: ((_ delta: CGFloat, _ allColumns: Bool) -> Void)?
    /// 끌기를 시작할 때. 시작 너비를 기억하는 용도.
    var onBeginDrag: (() -> Void)?
    var onDoubleClick: (() -> Void)?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.separator.setFill()
        NSRect(x: bounds.maxX - 1, y: 6, width: 1, height: max(0, bounds.height - 12)).fill()
        // Finder처럼 아래쪽에 작은 손잡이 표시를 둔다.
        NSColor.tertiaryLabelColor.setFill()
        for offset in [CGFloat(2), 4] {
            NSRect(x: bounds.maxX - 1 - offset, y: bounds.height - 16, width: 1, height: 10).fill()
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        guard let window else { return }
        onBeginDrag?()
        let start = event.locationInWindow.x
        let allColumns = event.modifierFlags.contains(.option)
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            onDrag?(next.locationInWindow.x - start, allColumns)
            if next.type == .leftMouseUp { break }
        }
    }
}
