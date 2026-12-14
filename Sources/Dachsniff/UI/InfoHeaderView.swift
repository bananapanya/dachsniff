import AppKit

/// 정보 창 맨 위: 아이콘, 이름, 크기, 수정일(또는 부제).
final class InfoHeaderView: NSView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")
    private let sizeField = NSTextField(labelWithString: "")
    private let subtitleField = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.imageScaling = .scaleProportionallyUpOrDown

        nameField.font = .systemFont(ofSize: 15, weight: .semibold)
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameField.isSelectable = true

        sizeField.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        sizeField.textColor = .secondaryLabelColor
        sizeField.alignment = .right
        sizeField.setContentCompressionResistancePriority(.required, for: .horizontal)
        sizeField.setContentHuggingPriority(.required, for: .horizontal)

        subtitleField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.lineBreakMode = .byTruncatingTail
        subtitleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let title = NSStackView(views: [nameField])
        title.addView(sizeField, in: .trailing)
        title.alignment = .firstBaseline
        let text = NSStackView(views: [title, subtitleField])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3
        for view in [iconView, text] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconView.topAnchor.constraint(equalTo: topAnchor),
            iconView.bottomAnchor.constraint(equalTo: bottomAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 44),
            iconView.heightAnchor.constraint(equalToConstant: 44),
            text.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            text.trailingAnchor.constraint(equalTo: trailingAnchor),
            text.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            title.widthAnchor.constraint(equalTo: text.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    func update(icon: NSImage?, name: String, size: String, subtitle: String) {
        iconView.image = icon
        nameField.stringValue = name
        nameField.toolTip = name
        sizeField.stringValue = size
        subtitleField.stringValue = subtitle
        subtitleField.isHidden = subtitle.isEmpty
    }

    func updateSize(_ size: String) {
        sizeField.stringValue = size
    }
}
