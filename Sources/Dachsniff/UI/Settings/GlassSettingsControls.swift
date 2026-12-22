import AppKit
import DachsniffCore

/// 재질을 바꿔도 창 크기와 테마 견본의 위치가 움직이지 않도록 조절기를 같은 자리에 둔다.
final class GlassSettingsControls: NSObject {
    private let appearance: AppearanceSettingsControlling
    private let transparency = Adjustment("투명도")
    private let tint = Adjustment("색 농도")
    private let reset = NSButton(title: "기본값 복원", target: nil, action: nil)

    init(appearance: AppearanceSettingsControlling) {
        self.appearance = appearance
        super.init()
    }

    func makeSection() -> NSView {
        reset.bezelStyle = .inline
        reset.controlSize = .small
        reset.identifier = .init("glass.reset")
        transparency.slider.identifier = .init("glass.transparency")
        tint.slider.identifier = .init("glass.tint")
        reset.target = self
        reset.action = #selector(resetValues)
        reset.toolTip = "투명도와 색 농도만 기본값으로 복원"
        let heading = SettingsUI.row(SettingsUI.heading("리퀴드 글라스"), trailing: reset)
        let rows = NSStackView(views: [transparency.row, tint.row])
        rows.orientation = .vertical
        rows.spacing = 12
        for adjustment in [transparency, tint] {
            adjustment.slider.target = self
            adjustment.slider.action = #selector(adjust)
        }
        let content = SettingsUI.row(rows, trailing: MaterialSample())
        return SettingsUI.section([heading, content], spacing: 8)
    }

    func refresh() {
        let enabled = appearance.material.usesLiquid(
            for: appearance.themeID, reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        transparency.update(appearance.glass.transparency, enabled: enabled)
        tint.update(appearance.glass.tint, enabled: enabled)
        reset.isEnabled = enabled && appearance.glass != .standard
    }

    @objc private func adjust() {
        appearance.glass = GlassAppearance(transparency: transparency.value, tint: tint.value)
        refresh()
    }

    @objc private func resetValues() {
        appearance.glass = .standard
        refresh()
    }

    private final class Adjustment {
        let slider = NSSlider()
        let row: NSStackView
        private let label: NSTextField
        private let number = NSTextField(labelWithString: "")
        var value: Int { Int(slider.doubleValue.rounded()) }

        init(_ title: String) {
            label = NSTextField(labelWithString: title)
            row = NSStackView(views: [label, slider, number])
            label.widthAnchor.constraint(equalToConstant: 50).isActive = true
            slider.minValue = 0
            slider.maxValue = 100
            slider.isContinuous = true
            slider.widthAnchor.constraint(equalToConstant: 174).isActive = true
            slider.setAccessibilityLabel("리퀴드 글라스 \(title)")
            number.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
            number.alignment = .right
            number.widthAnchor.constraint(equalToConstant: 38).isActive = true
            number.setAccessibilityElement(false)
        }

        func update(_ percent: Int, enabled: Bool) {
            slider.isEnabled = enabled
            if value != percent { slider.integerValue = percent }
            number.stringValue = "\(percent)%"
            slider.setAccessibilityValueDescription(number.stringValue)
            label.textColor = enabled ? .labelColor : .secondaryLabelColor
            number.textColor = enabled ? .secondaryLabelColor : .tertiaryLabelColor
        }
    }
}

/// 실제 검색창과 같은 바탕을 쓴다. 탐색 창이 닫혀 있을 때도 효과를 확인할 수 있다.
private final class MaterialSample: NSView {
    private let surface = ChromeSurface(style: .field)
    private let symbol = NSImageView()
    private let text = NSTextField(labelWithString: "검색")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        symbol.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        symbol.contentTintColor = Theme.indicator
        text.font = .systemFont(ofSize: 12, weight: .medium)
        text.textColor = .secondaryLabelColor
        [surface, symbol, text].forEach { addSubview($0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("검색창 재질 미리보기")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    override var intrinsicContentSize: NSSize { NSSize(width: 132, height: 60) }

    override func layout() {
        super.layout()
        surface.frame = bounds.insetBy(dx: 12, dy: 15)
        symbol.frame = NSRect(x: 22, y: bounds.midY - 7, width: 14, height: 14)
        text.frame = NSRect(x: 41, y: bounds.midY - 8, width: 60, height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        // 유리 뒤로 비치는 것은 파일 목록이다. 목록의 줄과 선택한 행을 그대로 깔아 투명도를 비교한다.
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).addClip()
        Theme.content.setFill()
        bounds.fill()
        let ink = NSColor.secondaryLabelColor
        let height: CGFloat = 12
        for row in 0..<Int((bounds.height / height).rounded(.up)) {
            let line = NSRect(x: 0, y: CGFloat(row) * height, width: bounds.width, height: height)
            let selected = row == 2
            if selected {
                Theme.selection.setFill()
                line.fill()
            }
            (selected ? NSColor.alternateSelectedControlTextColor : ink).setFill()
            NSRect(x: 8, y: line.midY - 1, width: CGFloat(58 - row % 3 * 12), height: 2).fill()
            NSRect(x: bounds.maxX - 30, y: line.midY - 1, width: 22, height: 2).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
