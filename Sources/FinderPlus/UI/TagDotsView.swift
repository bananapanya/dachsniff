import AppKit
import FinderPlusCore

/// 목록 이름 칸에 붙이는 태그 점. Finder처럼 색 있는 태그의 최근 3개를 겹쳐 그린다.
///
/// 겹친 부분은 뒤 점을 둥글게 도려내 배경이 비치게 하므로, 선택된 행이든 아니든 테두리 색을 따로 맞출 필요가 없다.
/// 색 있는 태그가 없으면 크기가 0이 된다(`intrinsicContentSize` 너비 0).
final class TagDotsView: NSView {
    var tags: [FinderTag] = [] {
        didSet {
            let colors = TagCatalog.dotColors(for: tags, limit: maximumDots)
            guard colors != self.colors || tags != oldValue else { return }
            self.colors = colors
            updateAccessibility()
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    /// 점 지름(포인트). 목록 글꼴에 맞춰 바꿀 수 있다.
    var dotDiameter: CGFloat = 10 {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    var maximumDots = 3

    /// 표 셀이 선택 상태에 따라 넘겨준다. 강조된 행에서는 점에 흰 테두리를 둘러 보이게 한다.
    @objc var backgroundStyle: NSView.BackgroundStyle = .normal {
        didSet { needsDisplay = true }
    }

    private var colors: [TagColor] = []
    /// 겹친 점 사이 간격(지름 대비 다음 점이 시작하는 위치).
    private var step: CGFloat { dotDiameter * 0.55 }
    /// 도려내는 테두리 두께.
    private let gap: CGFloat = 1.2

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // 도려내기(`.clear`)가 창 뒤까지 뚫지 않도록 자기 레이어에 그린다.
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        guard !colors.isEmpty else { return NSSize(width: 0, height: dotDiameter + gap * 2) }
        let width = dotDiameter + CGFloat(colors.count - 1) * step + gap * 2
        return NSSize(width: ceil(width), height: ceil(dotDiameter + gap * 2))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current, !colors.isEmpty else { return }
        let top = ((bounds.height - dotDiameter) / 2).rounded(.down)
        for (index, color) in colors.enumerated() {
            let rect = NSRect(x: gap + CGFloat(index) * step, y: top, width: dotDiameter, height: dotDiameter)
            if index > 0 {
                // 앞 점과 겹치는 자리를 테두리만큼 더 크게 비운다.
                context.saveGraphicsState()
                context.compositingOperation = .clear
                NSBezierPath(ovalIn: rect.insetBy(dx: -gap, dy: -gap)).fill()
                context.restoreGraphicsState()
            }
            drawDot(color, in: rect)
        }
    }

    private func drawDot(_ color: TagColor, in rect: NSRect) {
        guard let fill = color.nsColor else { return }
        let path = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
        fill.setFill()
        path.fill()
        path.lineWidth = 1
        if backgroundStyle == .emphasized {
            NSColor.alternateSelectedControlTextColor.setStroke()
        } else {
            (fill.shadow(withLevel: 0.15) ?? fill).setStroke()
        }
        path.stroke()
    }

    private func updateAccessibility() {
        let names = tags.map(\.name)
        setAccessibilityLabel(names.isEmpty ? nil : "태그: " + names.joined(separator: ", "))
        toolTip = names.isEmpty ? nil : names.joined(separator: ", ")
    }
}
