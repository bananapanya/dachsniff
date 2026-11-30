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

        nameField.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameField.isSelectable = true

        sizeField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        sizeField.textColor = .secondaryLabelColor
        sizeField.alignment = .right
        sizeField.setContentCompressionResistancePriority(.required, for: .horizontal)
        sizeField.setContentHuggingPriority(.required, for: .horizontal)

        subtitleField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.lineBreakMode = .byTruncatingTail
        subtitleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for view in [iconView, nameField, sizeField, subtitleField] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconView.topAnchor.constraint(equalTo: topAnchor),
            iconView.bottomAnchor.constraint(equalTo: bottomAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 40),
            iconView.heightAnchor.constraint(equalToConstant: 40),

            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            nameField.bottomAnchor.constraint(equalTo: iconView.centerYAnchor, constant: -1),
            sizeField.leadingAnchor.constraint(greaterThanOrEqualTo: nameField.trailingAnchor, constant: 8),
            sizeField.trailingAnchor.constraint(equalTo: trailingAnchor),
            sizeField.firstBaselineAnchor.constraint(equalTo: nameField.firstBaselineAnchor),

            subtitleField.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
            subtitleField.topAnchor.constraint(equalTo: iconView.centerYAnchor, constant: 1),
            subtitleField.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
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
    }

    func updateSize(_ size: String) {
        sizeField.stringValue = size
    }
}
