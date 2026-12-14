import AppKit

/// 탭과 도구 막대의 공통 바탕. 재질을 교체해도 단추와 편집기의 계층·포커스는 그대로 둔다.
final class ChromeSurface: NSView {
    enum Style {
        case group
        case field
        case selection
    }

    private let style: Style
    private var effect: NSView?
    private var tint: GlassTintView?
    private var observation: NotificationObservation?

    var cornerRadius: CGFloat {
        let half = max(0, min(bounds.width, bounds.height) / 2)
        return effect == nil ? min(half, style == .selection ? 10 : 11) : half
    }

    init(style: Style) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        setAccessibilityElement(false)
        observation = NotificationObservation(name: ThemeManager.didChangeNotification, object: nil) { [weak self] in
            self?.applyMaterial()
        }
        applyMaterial()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func applyMaterial() {
        let liquid = ThemeManager.shared.usesGlassMaterial
        if liquid && effect == nil {
            let view = makeEffect()
            view.setAccessibilityElement(false)
            addSubview(view)
            effect = view
            let overlay = GlassTintView(base: style == .group ? Self.groupBase : Self.raisedBase)
            addSubview(overlay)
            tint = overlay
        } else if !liquid {
            effect?.removeFromSuperview()
            effect = nil
            tint?.removeFromSuperview()
            tint = nil
        }
        needsLayout = true
        needsDisplay = true
    }

    private static let groupBase = Theme.dynamic("theme.glassGroup") { dark, _ in
        Theme.surface.blended(withFraction: dark ? 0.07 : 0.055, of: dark ? .white : .black) ?? Theme.surface
    }

    private static let raisedBase = Theme.dynamic("theme.glassRaised") { dark, _ in
        dark ? Theme.surface.blended(withFraction: 0.12, of: .white) ?? Theme.surface : Theme.field
    }

    private func makeEffect() -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            return NSGlassEffectView()
        }
        #endif
        let frost = NSVisualEffectView()
        frost.material = .popover
        frost.blendingMode = .withinWindow
        frost.wantsLayer = true
        frost.layer?.masksToBounds = true
        return frost
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = cornerRadius
        guard let effect else { return }
        effect.frame = bounds
        tint?.frame = bounds
        tint?.radius = cornerRadius
        #if compiler(>=6.2)
        if #available(macOS 26, *), let glass = effect as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
            return
        }
        #endif
        effect.layer?.cornerRadius = cornerRadius
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let raised = style != .group
        let color: NSColor
        switch style {
        case .group: color = Theme.track
        case .field: color = Theme.field
        case .selection: color = Theme.raised
        }
        // 유리 앞의 GlassTintView가 바탕을 조절한다. 뒤에 불투명한 입력란 색을 남기지 않는다.
        layer.backgroundColor = effect == nil ? color.cgColor : nil
        layer.shadowOpacity = raised && effect == nil ? (dark ? 0.2 : 0.09) : 0
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 0, height: -0.7)
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        layer.borderWidth = contrast ? 1 : 0
        layer.borderColor = contrast ? NSColor.secondaryLabelColor.cgColor : nil
    }
}
