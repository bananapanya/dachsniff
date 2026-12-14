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
        } else if !liquid {
            effect?.removeFromSuperview()
            effect = nil
        }
        needsLayout = true
        needsDisplay = true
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
        // 유리 뒤에도 옅게 색을 남겨 단색 바탕 위에서 단추 무리와 경로가 구분되게 한다.
        layer.backgroundColor = (effect != nil && raised && !dark ? color.withAlphaComponent(0.55) : color).cgColor
        layer.shadowOpacity = raised && effect == nil ? (dark ? 0.2 : 0.09) : 0
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 0, height: -0.7)
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        layer.borderWidth = contrast ? 1 : 0
        layer.borderColor = contrast ? NSColor.secondaryLabelColor.cgColor : nil
    }
}
