import AppKit
import UniformTypeIdentifiers
import FinderPlusCore

/// 충돌 대화상자의 본문: 새 항목과 기존 항목의 크기·수정일을 나란히 보여 준다.
/// 더 최신이거나 더 큰 쪽에는 표시가 붙어 어느 쪽을 남길지 바로 판단할 수 있다.
final class ConflictComparisonView: NSView {
    static let width: CGFloat = 420

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    init(model: ConflictPromptModel) {
        super.init(frame: .zero)
        let columns = NSStackView(views: [
            column(title: "새 항목", item: model.source, side: .source, model: model),
            column(title: "기존 항목", item: model.existing, side: .existing, model: model),
        ])
        columns.orientation = .horizontal
        columns.distribution = .fillEqually
        columns.alignment = .top
        columns.spacing = 10
        columns.translatesAutoresizingMaskIntoConstraints = false
        addSubview(columns)
        NSLayoutConstraint.activate([
            columns.topAnchor.constraint(equalTo: topAnchor),
            columns.bottomAnchor.constraint(equalTo: bottomAnchor),
            columns.leadingAnchor.constraint(equalTo: leadingAnchor),
            columns.trailingAnchor.constraint(equalTo: trailingAnchor),
            widthAnchor.constraint(equalToConstant: Self.width),
        ])
        // NSAlert는 접근 뷰의 frame을 그대로 쓴다.
        frame = NSRect(origin: .zero, size: NSSize(width: Self.width, height: fittingSize.height))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - 열

    private func column(
        title: String, item: ConflictPromptModel.Item, side: ConflictPromptModel.Side, model: ConflictPromptModel
    ) -> NSView {
        let card = CardView()

        let icon = NSImageView(image: Self.icon(for: item))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
        ])
        let header = NSStackView(views: [
            icon, label(title, font: .systemFont(ofSize: 12, weight: .semibold), color: .secondaryLabelColor),
        ])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 6

        let sizeText = item.size.map(OperationProgressFormatter.byteString) ?? (item.isDirectory ? "폴더" : "--")
        let dateText = item.modified.map(Self.dateFormatter.string(from:)) ?? "--"
        let body = NSStackView(views: [
            detail("크기", sizeText, badge: model.largerSide == side ? "더 큼" : nil),
            detail("수정일", dateText, badge: model.newerSide == side ? "더 최신" : nil),
        ])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 6

        let content = NSStackView(views: [header, body])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            content.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -10),
        ])
        return card
    }

    /// 이름표 줄("크기", 해당하면 옆에 "더 큼" 표시) 아래에 값을 둔다.
    private func detail(_ name: String, _ value: String, badge: String?) -> NSView {
        var titleViews: [NSView] = [label(name, font: .systemFont(ofSize: 10), color: .tertiaryLabelColor)]
        if let badge {
            titleViews.append(label(badge, font: .systemFont(ofSize: 10, weight: .semibold), color: .systemGreen))
        }
        let titleRow = NSStackView(views: titleViews)
        titleRow.orientation = .horizontal
        titleRow.spacing = 6
        let valueLabel = label(value, font: .systemFont(ofSize: 12), color: .labelColor)
        let stack = NSStackView(views: [titleRow, valueLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        return stack
    }

    /// 실제 항목이면 그 아이콘, 아니면(가짜 값 등) 종류에 맞는 일반 아이콘.
    private static func icon(for item: ConflictPromptModel.Item) -> NSImage {
        if FileManager.default.fileExists(atPath: item.url.path) {
            return NSWorkspace.shared.icon(forFile: item.url.path)
        }
        let type = item.isDirectory ? UTType.folder : (UTType(filenameExtension: item.url.pathExtension) ?? .data)
        return NSWorkspace.shared.icon(for: type)
    }

    private func label(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
}

/// 둥근 테두리 카드. 레이어 색은 외관이 바뀔 때 `updateLayer`에서 다시 정한다.
private final class CardView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.04).cgColor
        }
    }
}
