import AppKit
import DachsniffCore

/// 보기 방식 기호(Finder와 같은 순서: ⌘1 아이콘, ⌘2 목록, ⌘3 컬럼, ⌘4 갤러리).
enum ViewModeSymbol {
    static let order: [ViewMode] = [.icon, .list, .column, .gallery]

    static func name(_ mode: ViewMode) -> String {
        switch mode {
        case .icon: return "square.grid.2x2"
        case .list: return "list.bullet"
        case .column: return "rectangle.split.3x1"
        case .gallery: return "rectangle.bottomthird.inset.filled"
        }
    }

    static func tooltip(_ mode: ViewMode) -> String {
        "\(mode.title) 보기 (⌘\((order.firstIndex(of: mode) ?? 0) + 1))"
    }
}

/// 위쪽 줄의 보기 방식 단추 넷. 옅은 홈 안에서 고른 칸이 떠 있는 조각으로 보이고, 바꾸면 조각이 미끄러진다.
final class ViewModeSwitcher: NSView {
    private static let segmentSize = NSSize(width: 30, height: 26)

    var onSelect: ((ViewMode) -> Void)?

    private let buttons: [ToolbarButton]
    private let pill = RaisedPillView()
    private(set) var selectedMode: ViewMode?

    override init(frame frameRect: NSRect) {
        buttons = ViewModeSymbol.order.map { mode in
            let button = ToolbarButton(symbol: ViewModeSymbol.name(mode), label: "\(mode.title) 보기",
                                       pointSize: 12, weight: .medium, size: Self.segmentSize)
            button.shape = .grouped
            button.toolTip = ViewModeSymbol.tooltip(mode)
            button.setAccessibilityRole(.radioButton)
            return button
        }
        super.init(frame: frameRect)
        pill.isHidden = true
        addSubview(pill)
        for (index, button) in buttons.enumerated() {
            button.tag = index
            button.target = self
            button.action = #selector(segmentClicked(_:))
            addSubview(button)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("보기 방식")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.segmentSize.width * CGFloat(buttons.count), height: Self.segmentSize.height)
    }

    /// 고른 보기 방식을 보인다. 이미 보이던 상태에서 바뀌면 조각이 미끄러진다.
    func select(_ mode: ViewMode?) {
        let animated = selectedMode != nil && mode != nil && window != nil && !isHidden
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        selectedMode = mode
        for (index, button) in buttons.enumerated() {
            let isSelected = ViewModeSymbol.order[index] == mode
            button.suppressesBackground = isSelected
            button.setAccessibilityValue(isSelected ? 1 : 0)
        }
        guard let mode, let index = ViewModeSymbol.order.firstIndex(of: mode) else {
            pill.isHidden = true
            return
        }
        let target = buttonFrame(index)
        pill.isHidden = false
        if animated, pill.frame != target {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                pill.animator().frame = target
            }
        } else {
            pill.frame = target
        }
    }

    private func buttonFrame(_ index: Int) -> NSRect {
        NSRect(x: CGFloat(index) * Self.segmentSize.width, y: 0,
               width: Self.segmentSize.width, height: Self.segmentSize.height)
    }

    override func layout() {
        super.layout()
        for (index, button) in buttons.enumerated() {
            button.frame = buttonFrame(index)
        }
        if let mode = selectedMode, let index = ViewModeSymbol.order.firstIndex(of: mode) {
            pill.frame = buttonFrame(index)
        }
    }

    @objc private func segmentClicked(_ sender: ToolbarButton) {
        let mode = ViewModeSymbol.order[sender.tag]
        select(mode)
        onSelect?(mode)
    }
}

/// 홈 안에서 고른 칸. 라이트에서는 옅은 그림자로 떠 보인다.
private final class RaisedPillView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer.cornerRadius = ToolbarButton.groupedRadius
        layer.cornerCurve = .continuous
        if ThemeManager.shared.usesGlassMaterial {
            // 유리 위에서는 밝은 바탕끼리 겹쳐 선택이 흐려지지 않게 강조색을 옅게 얹는다.
            layer.backgroundColor = Theme.accent.withAlphaComponent(isDark ? 0.4 : 0.18).cgColor
        } else {
            layer.backgroundColor = Theme.raised.cgColor
        }
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = isDark ? 0 : 0.12
        layer.shadowRadius = 1.5
        layer.shadowOffset = CGSize(width: 0, height: -0.5)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// 좁은 칸에서 보기 방식 넷 대신 쓰는 단추 하나. 지금 보기 방식 기호와 작은 아래 화살표를 보이고, 누르면 메뉴를 연다.
final class ViewModeMenuButton: ToolbarButton {
    var onSelect: ((ViewMode) -> Void)?
    private var mode: ViewMode?

    init() {
        super.init(symbol: ViewModeSymbol.name(.list), label: "보기 방식", pointSize: 12, size: NSSize(width: 38, height: 26))
        imageOffset = -5
        shape = .grouped
        target = self
        action = #selector(showMenu(_:))
        setAccessibilityRole(.popUpButton)
    }

    func show(_ mode: ViewMode?) {
        self.mode = mode
        let title = mode?.title ?? "없음"
        setSymbol(ViewModeSymbol.name(mode ?? .list), label: "보기 방식", pointSize: 12)
        toolTip = "보기 방식: \(title)"
        setAccessibilityValue(title)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // 아래 화살표: 메뉴가 열린다는 표시.
        let x = bounds.maxX - 9
        let top = bounds.midY + (isFlipped ? -1.2 : 1.2)
        let bottom = bounds.midY + (isFlipped ? 1.3 : -1.3)
        let chevron = NSBezierPath()
        chevron.move(to: NSPoint(x: x - 2.5, y: top))
        chevron.line(to: NSPoint(x: x, y: bottom))
        chevron.line(to: NSPoint(x: x + 2.5, y: top))
        chevron.lineWidth = 1.3
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        NSColor.textColor.withAlphaComponent(glyphOpacity).setStroke()
        chevron.stroke()
    }

    @objc private func showMenu(_ sender: Any?) {
        let menu = NSMenu()
        for (index, mode) in ViewModeSymbol.order.enumerated() {
            let item = NSMenuItem(title: mode.title, action: #selector(pick(_:)), keyEquivalent: "\(index + 1)")
            item.keyEquivalentModifierMask = .command
            item.image = NSImage(systemSymbolName: ViewModeSymbol.name(mode), accessibilityDescription: nil)
            item.state = mode == self.mode ? .on : .off
            item.tag = index
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.height + 4 : -4), in: self)
    }

    @objc private func pick(_ sender: NSMenuItem) {
        let mode = ViewModeSymbol.order[sender.tag]
        show(mode)
        onSelect?(mode)
    }
}
