import AppKit

/// 비교 표의 이름 칸: 아이콘과 상대 경로. 상위 폴더는 옅게 적어 이름이 먼저 읽히게 한다.
final class FolderCompareNameCellView: NSTableCellView {
    private var path = ""

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let icon = NSImageView()
        let label = NSTextField(labelWithString: "")
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [icon, label] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        imageView = icon
        textField = label
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    func show(path: String, icon: NSImage) {
        self.path = path
        imageView?.image = icon
        textField?.toolTip = path
        render()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { render() }
    }

    private func render() {
        let selected = backgroundStyle == .emphasized
        let color: NSColor = selected ? .alternateSelectedControlTextColor : .labelColor
        let paragraph = NSMutableParagraphStyle()
        // 길면 가운데를 줄여 파일 이름이 남게 한다.
        paragraph.lineBreakMode = .byTruncatingMiddle
        let text = NSMutableAttributedString(string: path, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: color, .paragraphStyle: paragraph,
        ])
        let parent = (path as NSString).range(of: "/", options: .backwards)
        if parent.location != NSNotFound {
            let dimmed = selected ? color.withAlphaComponent(0.7) : .secondaryLabelColor
            text.addAttribute(.foregroundColor, value: dimmed, range: NSRange(location: 0, length: parent.upperBound))
        }
        textField?.attributedStringValue = text
    }
}
