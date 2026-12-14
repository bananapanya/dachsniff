import AppKit
import DachsniffCore

/// 같은 밝기에서 테마별 창과 목록 선택 색을 비교한다. 선택 표시는 색에만 의존하지 않는다.
final class ThemeSwatchCard: NSButton {
    private static let size = NSSize(width: 110, height: 90)
    let themeID: ThemeID
    var isChosen = false {
        didSet {
            needsDisplay = true
            setAccessibilityValue(isChosen ? 1 : 0)
        }
    }
    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    init(themeID: ThemeID) {
        self.themeID = themeID
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        toolTip = "\(themeID.title) 테마"
        setAccessibilityLabel("\(themeID.title) 테마")
        setAccessibilityRole(.radioButton)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .inVisibleRect, .activeInKeyWindow], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var intrinsicContentSize: NSSize { Self.size }
    override var isFlipped: Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        needsDisplay = true
    }

    // MARK: - 그리기

    private var cardPath: NSBezierPath {
        NSBezierPath(roundedRect: bounds, xRadius: 13, yRadius: 13)
    }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func color(_ role: ThemeRole) -> NSColor { ThemeManager.color(role, of: themeID, isDark: isDark) }

        if isChosen {
            color(.accent).withAlphaComponent(isDark ? 0.28 : 0.13).setFill()
            cardPath.fill()
        }
        if isHighlighted || isHovered {
            (isHighlighted ? Theme.pressed : Theme.hover).setFill()
            cardPath.fill()
        }

        let preview = NSRect(x: 6, y: 6, width: bounds.width - 12, height: 58)
        drawPreview(in: preview, color: color, isDark: isDark)
        drawName(below: preview, accent: color(.accent))
    }

    private func drawPreview(in rect: NSRect, color: (ThemeRole) -> NSColor, isDark: Bool) {
        let outline = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        let ink = (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.24)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()

        func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ fill: NSColor) {
            let bar = NSRect(x: x, y: y, width: width, height: height)
            fill.setFill()
            NSBezierPath(roundedRect: bar, xRadius: height / 2, yRadius: height / 2).fill()
        }

        color(.content).setFill()
        rect.fill()
        let sidebar = NSRect(x: rect.minX, y: rect.minY, width: 24, height: rect.height)
        color(.sidebar).setFill()
        sidebar.fill()
        for i in 0..<3 { pill(rect.minX + 5 + CGFloat(i * 5), rect.minY + 5, 3, 3, ink) }
        for i in 0..<4 { pill(rect.minX + 5, rect.minY + 17 + CGFloat(i * 7), 14, 2, ink) }

        let x = sidebar.maxX
        let width = rect.maxX - x
        let tabs = NSRect(x: x, y: rect.minY, width: width, height: 11)
        Theme.drawChrome(in: tabs, theme: themeID, color: color)
        pill(x + 4, tabs.minY + 2, 26, 7, isDark ? .white.withAlphaComponent(0.16) : color(.field))
        pill(x + 9, tabs.minY + 4.5, 16, 2, ink)

        let toolbar = NSRect(x: x, y: tabs.maxY, width: width, height: 10)
        color(.surface).setFill()
        toolbar.fill()
        pill(x + 4, toolbar.minY + 2, 10, 5, color(.field))
        pill(x + 17, toolbar.minY + 2, width - 38, 5, color(.field))
        pill(toolbar.maxX - 18, toolbar.minY + 2, 14, 5, color(.field))

        for i in 0..<4 {
            let y = toolbar.maxY + 6 + CGFloat(i * 8)
            if i == 1 { pill(x + 3, y - 2.5, width - 6, 7, color(.accent)) }
            let text = i == 1 ? NSColor.white.withAlphaComponent(0.9) : ink
            pill(x + 8, y, CGFloat(32 - i * 4), 2, text)
            pill(rect.maxX - 18, y, 10, 2, text)
        }
        NSGraphicsContext.restoreGraphicsState()

        // 밝은 견본이 같은 톤의 설정 창에 묻히지 않도록 가장자리만 살짝 눌러 준다.
        (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.10).setStroke()
        outline.lineWidth = 1 / (window?.backingScaleFactor ?? 1)
        outline.stroke()
    }

    private func drawName(below preview: NSRect, accent: NSColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: isChosen ? .semibold : .regular),
            .foregroundColor: isChosen || isHovered ? NSColor.labelColor : NSColor.secondaryLabelColor,
        ]
        let name = themeID.title as NSString
        let size = name.size(withAttributes: attributes)
        let start = bounds.midX - (size.width + (isChosen ? 16 : 0)) / 2
        let center = preview.maxY + 12
        if isChosen {
            let symbol = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [.white, accent]))
            symbol?.draw(in: NSRect(x: start, y: center - 6, width: 12, height: 12),
                         from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let point = NSPoint(x: (start + (isChosen ? 16 : 0)).rounded(), y: (center - size.height / 2).rounded())
        name.draw(at: point, withAttributes: attributes)
    }

    override func drawFocusRingMask() { cardPath.fill() }
    override var focusRingMaskBounds: NSRect { bounds }
}
