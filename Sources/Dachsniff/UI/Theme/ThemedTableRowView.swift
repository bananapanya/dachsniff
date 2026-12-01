import AppKit

/// 목록·컬럼 보기의 행. 테마일 때는 선택 강조와 줄무늬를 테마 색으로 그린다. 기본 테마는 시스템이 그린다.
///
/// 포커스가 있는 선택(`isEmphasized`)은 강조색(셀 글자는 시스템이 흰색으로 바꾼다), 없는 선택은 옅은 강조색이다.
final class ThemedTableRowView: NSTableRowView {
    private weak var table: NSTableView?

    init(table: NSTableView) {
        self.table = table
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    override func drawSelection(in dirtyRect: NSRect) {
        guard ThemeManager.shared.isCustom, selectionHighlightStyle != .none else {
            return super.drawSelection(in: dirtyRect)
        }
        (isEmphasized ? Theme.selection : Theme.unemphasizedSelection).setFill()
        guard isInsetStyle else {
            bounds.fill()
            return
        }
        // 이어서 선택된 행끼리는 붙여 그린다(위·아래 모서리를 둥글리지 않는다).
        let rect = bounds.insetBy(dx: 10, dy: 0)
        let radius: CGFloat = 5
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        let topY = isFlipped ? rect.minY : rect.maxY - radius
        let bottomY = isFlipped ? rect.maxY - radius : rect.minY
        if isPreviousRowSelected { path.append(NSBezierPath(rect: NSRect(x: rect.minX, y: topY, width: rect.width, height: radius))) }
        if isNextRowSelected { path.append(NSBezierPath(rect: NSRect(x: rect.minX, y: bottomY, width: rect.width, height: radius))) }
        path.windingRule = .nonZero
        path.fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard ThemeManager.shared.isCustom, !isGroupRowStyle else {
            return super.drawBackground(in: dirtyRect)
        }
        let row = table?.row(for: self) ?? -1
        let isStripe = table?.usesAlternatingRowBackgroundColors == true && row >= 0 && !row.isMultiple(of: 2)
        (isStripe ? Theme.stripe : Theme.content).setFill()
        dirtyRect.fill()
    }

    private var isInsetStyle: Bool {
        guard let table else { return false }
        return table.effectiveStyle == .inset || table.effectiveStyle == .sourceList
    }
}
