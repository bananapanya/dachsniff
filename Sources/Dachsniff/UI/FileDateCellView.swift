import AppKit

/// 열 너비가 바뀌면 전체 일시 → 날짜 → 월일 순으로 들어가는 형식을 고른다.
/// 조절 중에는 문자열을 다시 만들지 않고 보이는 셀에서만 미리 잰 폭을 비교한다.
final class FileDateCellView: NSTableCellView {
    private var labels: [(text: String, width: CGFloat)] = []

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = label
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    func show(_ strings: [String], font: NSFont) {
        textField?.font = font
        labels = strings.map { ($0, ceil(($0 as NSString).size(withAttributes: [.font: font]).width)) }
        textField?.setAccessibilityValue(strings.first)
        updateLabel()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateLabel()
    }

    private func updateLabel() {
        guard let textField, let full = labels.first?.text else { return }
        let text = labels.first { $0.width <= bounds.width - 8 }?.text ?? labels.last?.text ?? full
        if textField.stringValue != text { textField.stringValue = text }
        toolTip = text == full ? nil : full
    }
}
