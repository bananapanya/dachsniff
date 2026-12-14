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

final class FileTableView: NSTableView {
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

    /// 테마일 때 행이 없는 아래쪽까지 테마의 줄무늬를 이어 그린다(행 자체는 `ThemedTableRowView`가 그린다).
    override func drawBackground(inClipRect clipRect: NSRect) {
        guard ThemeManager.shared.isCustom else { return super.drawBackground(inClipRect: clipRect) }
        Theme.content.setFill()
        clipRect.fill()
        let height = rowHeight + intercellSpacing.height
        guard usesAlternatingRowBackgroundColors, height > 0 else { return }
        Theme.stripe.setFill()
        var index = max(Int((clipRect.minY / height).rounded(.down)), 0)
        while CGFloat(index) * height < clipRect.maxY {
            if index % 2 == 1 {
                NSRect(x: clipRect.minX, y: CGFloat(index) * height, width: clipRect.width, height: height).fill()
            }
            index += 1
        }
    }

    /// 기다리는 천천히 두 번 누르기를 버린다(두 번째 누름, 키 입력, 선택 변경, 끌기).
    func cancelPendingRename() {
        pendingSlowClick?.cancel()
        pendingSlowClick = nil
    }
}
