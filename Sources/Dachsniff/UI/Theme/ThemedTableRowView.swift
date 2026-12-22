import AppKit

/// 목록·컬럼·퀵서치의 행. 기본 테마는 시스템이 선택 강조를 그린다.
///
/// 포커스가 있는 선택(`isEmphasized`)은 강조색(셀 글자는 시스템이 흰색으로 바꾼다), 없는 선택은 옅은 강조색이다.
class ThemedTableRowView: NSTableRowView {
    /// 시스템이 그리는 선택 바탕의 좌우 여백과 같다. 줄무늬와 선택의 가장자리가 어긋나지 않게 한다.
    private static let inset: CGFloat = 10

    private weak var table: NSTableView?

    init(table: NSTableView) {
        self.table = table
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    /// 뒤에 있는 창에서도 아이콘과 이름을 잡아 바로 끌 수 있게 표가 첫 클릭과 창 순서를 처리한다.
    /// 편집 중인 이름과 펼치기·크기 계산 버튼은 그대로 입력을 받는다.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        guard let cell = hit.superview as? NSTableCellView else { return hit }
        if hit === cell.imageView { return nil }
        if let name = cell.textField, hit === name, !name.isEditable, !name.isSelectable { return nil }
        return hit
    }

    // 연속 선택의 시작·끝이 달라져도 AppKit은 이웃 행을 무효화하지 않는다.
    override var isPreviousRowSelected: Bool {
        didSet { if oldValue != isPreviousRowSelected { needsDisplay = true } }
    }

    override var isNextRowSelected: Bool {
        didSet { if oldValue != isNextRowSelected { needsDisplay = true } }
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard ThemeManager.shared.isCustom, selectionHighlightStyle != .none else {
            return super.drawSelection(in: dirtyRect)
        }
        (isEmphasized ? Theme.selection : Theme.unemphasizedSelection).setFill()
        let radius: CGFloat = 6
        var rect = bounds.insetBy(dx: Self.inset, dy: 0)
        if isPreviousRowSelected {
            rect.origin.y -= radius
            rect.size.height += radius
        }
        if isNextRowSelected { rect.size.height += radius }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard let table, !isTargetForDropOperation else {
            return super.drawBackground(in: dirtyRect)
        }
        Theme.content.setFill()
        dirtyRect.fill()
        guard table.usesAlternatingRowBackgroundColors, !isGroupRowStyle else { return }
        let row = table.row(for: self)
        guard row >= 0, !row.isMultiple(of: 2) else { return }
        let stripe = ThemeManager.shared.isCustom ? Theme.stripe : NSColor.alternatingContentBackgroundColors.last ?? backgroundColor
        stripe.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: Self.inset, dy: 0), xRadius: 6, yRadius: 6).fill()
    }
}
