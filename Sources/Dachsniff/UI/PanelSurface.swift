import AppKit

/// 설정과 보조 창에서 같은 테마 바탕 위에 관련 항목을 묶어 보여 준다.
final class PanelBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Theme.surface.setFill()
        dirtyRect.fill()
    }
}

class PanelSection: NSStackView {
    static func group(_ views: [NSView], inset: CGFloat = 12, spacing: CGFloat = 10) -> PanelSection {
        let stack = PanelSection(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        return stack
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let color = dark ? NSColor.white.withAlphaComponent(0.06) : Theme.field.withAlphaComponent(0.78)
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            NSColor.secondaryLabelColor.setStroke()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13.5, yRadius: 13.5).stroke()
        }
    }
}
