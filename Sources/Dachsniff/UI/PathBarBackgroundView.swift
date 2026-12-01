import AppKit

/// 경로 바 배경. 빈 영역을 클릭하면 편집 모드로 들어가기 위한 클릭 전달을 맡는다.
final class PathBarBackgroundView: NSView {
    var onClick: (() -> Void)?

    private var material: NSView?
    private var observation: NotificationObservation?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        observation = NotificationObservation(name: ThemeManager.didChangeNotification, object: nil) { [weak self] in
            self?.updateMaterial()
        }
        updateMaterial()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    private func updateMaterial() {
        let usesGlass = ThemeManager.shared.usesGlassMaterial
        guard usesGlass != (material != nil) else { return }
        if usesGlass {
            let background = makeGlassBackground()
            background.frame = bounds
            background.autoresizingMask = [.width, .height]
            background.setAccessibilityElement(false)
            addSubview(background, positioned: .below, relativeTo: nil)
            material = background
        } else {
            material?.removeFromSuperview()
            material = nil
        }
        needsDisplay = true
    }

    private func makeGlassBackground() -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 13
            return glass
        }
        #endif
        let frost = NSVisualEffectView()
        frost.material = .popover
        frost.blendingMode = .withinWindow
        frost.wantsLayer = true
        frost.layer?.cornerRadius = 13
        frost.layer?.masksToBounds = true
        return frost
    }

    override var wantsUpdateLayer: Bool { true }

    /// 테마가 바뀌면 `ThemeManager`가 다시 그리게 하고, 그때 색을 다시 넘긴다(레이어 색은 넘긴 때 값으로 굳는다).
    override func updateLayer() {
        layer?.cornerRadius = material == nil ? 6 : 13
        layer?.borderWidth = material == nil ? 1 : 0
        layer?.borderColor = Theme.separator.cgColor
        layer?.backgroundColor = material == nil ? Theme.field.cgColor : nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if let material, let hit, hit.isDescendant(of: material) || hit === material { return self }
        return hit
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
