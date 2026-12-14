import AppKit

/// 테두리 없는 기호 단추. 마우스를 올리면 옅은 바탕(`Theme.hover`), 누르면 조금 짙은 바탕(`Theme.pressed`)을 그린다.
/// 위쪽 줄의 단추, 탭의 닫기·새 탭 단추, 보기 방식 단추가 같이 쓴다.
class ToolbarButton: NSButton {
    enum Shape {
        case rounded(CGFloat)
        case circle
        case grouped
    }

    /// 무리의 바깥 모서리에서 안쪽 여백만큼 줄인 곡률.
    static var groupedRadius: CGFloat { ThemeManager.shared.usesGlassMaterial ? 13 : 9 }

    var shape: Shape = .rounded(6) {
        didSet { needsDisplay = true; hover.needsDisplay = true }
    }
    var showsAccentBackground = false {
        didSet { needsDisplay = true }
    }
    /// 바탕 없이 기호만 진하게 보일지(보기 방식 무리에서 고른 칸은 바탕을 무리가 그린다).
    var suppressesBackground = false {
        didSet {
            guard suppressesBackground != oldValue else { return }
            updateHover(animated: false)
            needsDisplay = true
        }
    }
    /// 고정 크기. 자동 레이아웃과 직접 배치 모두 이 크기를 쓴다.
    var fixedSize: NSSize {
        didSet { invalidateIntrinsicContentSize() }
    }

    private let hover = ChromeHoverView()
    private(set) var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            updateHover(animated: !isHidden)
            needsDisplay = true
            onHoverChange?(isHovered)
        }
    }
    var onHoverChange: ((Bool) -> Void)?
    var contextMenuProvider: (() -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenuProvider?() ?? super.menu(for: event)
    }

    init(symbol: String, label: String, pointSize: CGFloat = 13, weight: NSFont.Weight = .regular, size: NSSize = NSSize(width: 28, height: 26)) {
        fixedSize = size
        super.init(frame: NSRect(origin: .zero, size: size))
        setSymbol(symbol, label: label, pointSize: pointSize, weight: weight)
        isBordered = false
        bezelStyle = .regularSquare
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        setButtonType(.momentaryChange)
        // 눌림은 바탕으로만 보인다(기본 눌림은 기호를 흐리게 해 깜박여 보인다).
        (cell as? NSButtonCell)?.highlightsBy = []
        (cell as? NSButtonCell)?.showsStateBy = []
        toolTip = label
        setAccessibilityLabel(label)
        hover.frame = bounds
        hover.shape = { [weak self] in self?.backgroundPath }
        addSubview(hover)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    func setSymbol(_ symbol: String, label: String, pointSize: CGFloat = 13, weight: NSFont.Weight = .regular) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(configuration)
    }

    override var intrinsicContentSize: NSSize { fixedSize }

    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            updateHover(animated: false)
            needsDisplay = true
        }
    }

    var glyphOpacity: CGFloat {
        guard isEnabled else { return 0.32 }
        if isHovered || suppressesBackground || showsAccentBackground || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            return 1
        }
        return 0.74
    }

    private func updateHover(animated: Bool) {
        ChromeMotion.showHover(hover, visible: isHovered && isEnabled && !suppressesBackground, animated: animated)
    }

    // MARK: - 그리기

    /// 기호를 가운데에서 가로로 옮길 거리(오른쪽에 다른 표시를 그리는 단추용).
    var imageOffset: CGFloat = 0 {
        didSet { needsDisplay = true }
    }

    /// 기호는 직접 그린다. 픽셀에 맞춰 가운데 둔다
    /// (셀이 그리면 작은 단추에서 기호 위아래가 잘리고, 1배 화면에서 반 픽셀에 걸려 흐려진다).
    override func draw(_ dirtyRect: NSRect) {
        if showsAccentBackground {
            Theme.selection.setFill()
            backgroundPath.fill()
        }
        if !suppressesBackground, isEnabled, isHighlighted {
            Theme.pressed.setFill()
            backgroundPath.fill()
        }
        // 반투명 팔레트 색은 기호 마스크에도 적용되므로 불투명 색을 쓰고 마지막에 한 번만 흐린다.
        let color = showsAccentBackground ? NSColor.white : .textColor
        guard let image, let tinted = image.withSymbolConfiguration(
            image.symbolConfiguration.applying(.init(paletteColors: [color]))) else { return }
        let size = tinted.size
        let rect = backingAlignedRect(
            NSRect(x: (bounds.width - size.width) / 2 + imageOffset, y: (bounds.height - size.height) / 2,
                   width: size.width, height: size.height),
            options: .alignAllEdgesNearest)
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: glyphOpacity, respectFlipped: true, hints: nil)
    }

    override func drawFocusRingMask() {
        backgroundPath.fill()
    }

    override var focusRingMaskBounds: NSRect { bounds }

    var backgroundPath: NSBezierPath {
        switch shape {
        case .grouped:
            return NSBezierPath(roundedRect: bounds, xRadius: Self.groupedRadius, yRadius: Self.groupedRadius)
        case .rounded(let radius):
            return NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        case .circle:
            let side = min(bounds.width, bounds.height)
            return NSBezierPath(ovalIn: NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side))
        }
    }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        hover.isHidden = flag
        needsDisplay = true
    }

    // MARK: - 마우스

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func viewDidHide() {
        super.viewDidHide()
        isHovered = false
        updateHover(animated: false)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        isHovered = false
        updateHover(animated: false)
    }
}
