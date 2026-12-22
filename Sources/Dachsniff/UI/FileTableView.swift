import AppKit

/// 목록에서 직접 처리하는 키 입력.
enum FileListKeyCommand {
    case open      // Return, Enter
    case preview   // Space
    case back      // Delete(Backspace)
    case cancel    // Esc

    init?(event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty else { return nil }

        switch event.keyCode {
        case 36, 76: self = .open
        case 49: self = .preview
        case 51: self = .back
        case 53: self = .cancel
        default: return nil
        }
    }
}

final class FileTableView: ContextMenuTableView {
    /// 처리했으면 true. false면 기본 동작으로 넘긴다.
    var onTreeKey: ((Bool) -> Bool)?
    var onKeyCommand: ((FileListKeyCommand) -> Bool)?
    /// 이미 혼자 선택된 행을 다시 누르고 두 번 누르기 간격이 지났을 때(Finder의 "천천히 두 번 누르기").
    /// 인자는 행과 누른 점(표 좌표). 이름 글자 위인지는 받는 쪽이 판단한다.
    var onSlowClick: ((_ row: Int, _ point: NSPoint) -> Void)?

    private var pendingSlowClick: DispatchWorkItem?
    /// 지금 누른 단추로 끌기가 시작됐는지. 끌었으면 천천히 두 번 누르기가 아니다.
    var didBeginDrag = false

    override func keyDown(with event: NSEvent) {
        cancelPendingRename()
        if (event.keyCode == 123 || event.keyCode == 124),
           event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty,
           onTreeKey?(event.keyCode == 124) == true { return }
        if let command = FileListKeyCommand(event: event), onKeyCommand?(command) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        cancelPendingRename()
        let point = convert(event.locationInWindow, from: nil)
        let row = row(at: point)
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        // 창이 앞에 있고 목록이 포커스를 가진 상태에서, 이미 혼자 선택된 행을 누른 경우만 해당한다.
        let wasSoleSelection = row >= 0 && plain && event.clickCount == 1
            && selectedRowIndexes == IndexSet(integer: row)
            && window?.isKeyWindow == true && window?.firstResponder === self
        didBeginDrag = false

        super.mouseDown(with: event)   // 단추를 뗄 때까지(또는 끌기가 시작될 때까지) 여기서 돈다.

        guard wasSoleSelection, !didBeginDrag, selectedRowIndexes == IndexSet(integer: row) else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.didBeginDrag, self.selectedRowIndexes == IndexSet(integer: row) else { return }
            self.pendingSlowClick = nil
            self.onSlowClick?(row, point)
        }
        pendingSlowClick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    }

    /// 항목이 있는 행에만 `ThemedTableRowView`가 줄무늬를 그린다. 빈 공간은 한 색으로 남긴다.
    override func drawBackground(inClipRect clipRect: NSRect) {
        Theme.content.setFill()
        clipRect.fill()
    }

    /// 기다리는 천천히 두 번 누르기를 버린다(두 번째 누름, 키 입력, 선택 변경, 끌기).
    func cancelPendingRename() {
        pendingSlowClick?.cancel()
        pendingSlowClick = nil
    }
}

/// 일부 macOS에서는 양방향 스크롤 시 표가 고정 스크롤 막대와 그 사이 모서리 밑까지 그려진다.
/// 시스템이 정한 여백에만 표의 바탕을 깐다. 겹쳐서 나타나는 막대의 동작과 표의 크기는 그대로 둔다.
final class FileTableScrollView: NSScrollView {
    private let backdrop = ScrollerBackdrop()

    override func tile() {
        super.tile()
        let insets = contentView.contentInsets
        backdrop.isHidden = scrollerStyle != .legacy || (insets.right == 0 && insets.left == 0 && insets.bottom == 0)
        guard !backdrop.isHidden else { return }
        if backdrop.superview == nil { addSubview(backdrop, positioned: .above, relativeTo: contentView) }
        backdrop.frame = contentView.frame
        backdrop.insets = insets
    }
}

private final class ScrollerBackdrop: NSView {
    var insets = NSEdgeInsets() {
        didSet { if !NSEdgeInsetsEqual(oldValue, insets) { needsDisplay = true } }
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        Theme.content.setFill()
        bounds.divided(atDistance: insets.bottom, from: .maxYEdge).slice.fill()
        bounds.divided(atDistance: insets.right, from: .maxXEdge).slice.fill()
        bounds.divided(atDistance: insets.left, from: .minXEdge).slice.fill()
    }
}

/// 기본 머리글의 명암·정렬 화살표·열 이동은 그대로 두고 색조만 목록에 맞춘다.
final class FileTableHeaderView: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard ThemeManager.shared.isCustom, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setBlendMode(.color)
        context.setFillColor(Theme.content.cgColor)
        context.fill(dirtyRect)
        context.restoreGState()
    }
}
