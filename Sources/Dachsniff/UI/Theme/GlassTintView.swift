import AppKit

/// 시스템 재질과 내용 사이에서 바탕과 강조색만 조절한다. 글자와 기호의 불투명도는 그대로 둔다.
final class GlassTintView: NSView {
    private let base: NSColor
    private var observation: NotificationObservation?
    var radius: CGFloat = 0 {
        didSet { if radius != oldValue { needsDisplay = true } }
    }

    init(base: NSColor) {
        self.base = base
        super.init(frame: .zero)
        setAccessibilityElement(false)
        observation = NotificationObservation(name: ThemeManager.glassDidChangeNotification, object: nil) { [weak self] in
            self?.needsDisplay = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    override func draw(_ dirtyRect: NSRect) {
        let manager = ThemeManager.shared
        let liquid = manager.usesGlassMaterial
        let glass = manager.glass
        let shape = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        base.withAlphaComponent(liquid ? glass.backgroundOpacity : 1).setFill()
        shape.fill()
        if liquid {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            Theme.accent.withAlphaComponent(glass.tintOpacity(isDark: dark)).setFill()
            shape.fill()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
