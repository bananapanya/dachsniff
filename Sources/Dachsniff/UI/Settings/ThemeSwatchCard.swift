import AppKit
import DachsniffCore

/// 설정 창의 테마 견본 하나: 작은 창 그림(탭 막대·사이드바·위쪽 줄·목록과 강조색으로 고른 줄)과 이름.
/// 지금 외관(라이트·다크)으로 그린다. 고른 견본은 강조색 테두리로 감싼다.
final class ThemeSwatchCard: NSButton {
    static let size = NSSize(width: 105, height: 82)
    private static let previewHeight: CGFloat = 56

    let themeID: ThemeID
    var isChosen = false {
        didSet {
            needsDisplay = true
            setAccessibilityValue(isChosen ? 1 : 0)
        }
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var intrinsicContentSize: NSSize { Self.size }
    override var isFlipped: Bool { true }

    // MARK: - 그리기

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func color(_ role: ThemeRole) -> NSColor { ThemeManager.color(role, of: themeID, isDark: isDark) }

        let preview = NSRect(x: 3, y: 3, width: bounds.width - 6, height: Self.previewHeight)
        if isChosen {
            // 테두리는 그 테마의 강조색(기본 테마는 시스템 강조색).
            color(.accent).setStroke()
            let ring = NSBezierPath(roundedRect: preview.insetBy(dx: -1.5, dy: -1.5), xRadius: 8.5, yRadius: 8.5)
            ring.lineWidth = 2.5
            ring.stroke()
        }
        drawPreview(in: preview, color: color, isDark: isDark)
        drawName(below: preview)
    }

    private func drawPreview(in rect: NSRect, color: (ThemeRole) -> NSColor, isDark: Bool) {
        let shape = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()

        color(.content).setFill()
        rect.fill()
        let chrome = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 11)
        Theme.drawChrome(in: chrome, theme: themeID, color: color)
        // 사이드바: 기본 테마는 반투명 바탕 대신 창 바탕색으로 보인다.
        let sidebar = NSRect(x: rect.minX, y: chrome.maxY, width: 22, height: rect.maxY - chrome.maxY)
        color(.sidebar).setFill()
        sidebar.fill()
        // 선택된 탭과 그 아래 위쪽 줄은 같은 바탕색으로 이어진다.
        let toolbar = NSRect(x: sidebar.maxX, y: chrome.maxY, width: rect.maxX - sidebar.maxX, height: 9)
        color(.surface).setFill()
        toolbar.fill()
        NSBezierPath(roundedRect: NSRect(x: sidebar.maxX + 4, y: chrome.minY + 3, width: 22, height: 10), xRadius: 2.5, yRadius: 2.5).fill()
        color(.accent).setFill()
        NSRect(x: sidebar.maxX + 6, y: chrome.minY + 3, width: 18, height: 1.5).fill()
        color(.separator).setFill()
        NSRect(x: sidebar.maxX, y: toolbar.maxY, width: toolbar.width, height: 1).fill()
        NSRect(x: sidebar.maxX, y: chrome.maxY, width: 1, height: rect.maxY - chrome.maxY).fill()

        // 목록 줄: 가운데 줄은 강조색으로 고른 줄.
        let ink = (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.22)
        for row in 0..<4 {
            let y = toolbar.maxY + 4 + CGFloat(row) * 7
            if row == 1 {
                color(.accent).setFill()
                NSRect(x: sidebar.maxX + 2, y: y - 2, width: toolbar.width - 4, height: 6).fill()
                NSColor.white.withAlphaComponent(0.9).setFill()
            } else {
                ink.setFill()
            }
            NSBezierPath(roundedRect: NSRect(x: sidebar.maxX + 5, y: y, width: CGFloat(28 - row * 4), height: 2), xRadius: 1, yRadius: 1).fill()
        }
        for row in 0..<3 {
            ink.setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.minX + 4, y: chrome.maxY + 5 + CGFloat(row) * 6, width: 13, height: 2), xRadius: 1, yRadius: 1).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        (isDark ? NSColor.white : NSColor.black).withAlphaComponent(0.12).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5)
        border.lineWidth = 1
        border.stroke()
    }

    private func drawName(below preview: NSRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: isChosen ? .semibold : .regular),
            .foregroundColor: isChosen ? NSColor.labelColor : NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ]
        let rect = NSRect(x: 0, y: preview.maxY + 5, width: bounds.width, height: 16)
        (themeID.title as NSString).draw(in: rect, withAttributes: attributes)
    }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: NSRect(x: 3, y: 3, width: bounds.width - 6, height: Self.previewHeight), xRadius: 7, yRadius: 7).fill()
    }

    override var focusRingMaskBounds: NSRect { bounds }
}
