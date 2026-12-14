import AppKit
import UniformTypeIdentifiers
import DachsniffCore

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
        let icon = NSImageView(image: Self.icon(for: item))
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
        ])
        let header = NSStackView(views: [
            icon, label(title, font: .systemFont(ofSize: 13, weight: .semibold), color: .labelColor),
        ])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 6

        let sizeText = item.size.map(OperationProgressFormatter.byteString) ?? (item.isDirectory ? "폴더" : "--")
        let dateText = item.modified.map(Self.dateFormatter.string(from:)) ?? "--"
        return PanelSection.group([
            header,
            detail("크기", sizeText, badge: model.largerSide == side ? "더 큼" : nil),
            detail("수정일", dateText, badge: model.newerSide == side ? "더 최신" : nil),
        ])
    }

    /// 이름표 줄("크기", 해당하면 옆에 "더 큼" 표시) 아래에 값을 둔다.
    private func detail(_ name: String, _ value: String, badge: String?) -> NSView {
        var titleViews: [NSView] = [label(name, font: .systemFont(ofSize: 11), color: .secondaryLabelColor)]
        if let badge {
            let text = label(badge, font: .systemFont(ofSize: 10, weight: .semibold), color: .labelColor)
            let mark = ComparisonMark(views: [text])
            mark.edgeInsets = NSEdgeInsets(top: 1, left: 6, bottom: 1, right: 6)
            mark.widthAnchor.constraint(equalToConstant: text.intrinsicContentSize.width + 12).isActive = true
            titleViews.append(mark)
        }
        let titleRow = NSStackView(views: titleViews)
        titleRow.orientation = .horizontal
        titleRow.spacing = 6
        titleRow.setHuggingPriority(.required, for: .horizontal)
        titleRow.heightAnchor.constraint(greaterThanOrEqualToConstant: 16).isActive = true
        let valueLabel = label(value, font: .monospacedDigitSystemFont(ofSize: 12, weight: .medium), color: .labelColor)
        valueLabel.toolTip = value
        let stack = NSStackView(views: [titleRow, valueLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        return stack
    }

    /// 항목의 아이콘. 디스크 읽기라 잠깐만 기다리고, 늦으면 종류에 맞는 일반 아이콘.
    private static func icon(for item: ConflictPromptModel.Item) -> NSImage {
        MetadataLookup.icons.value(forPath: item.url.path) {
            let type = item.isDirectory ? UTType.folder : (UTType(filenameExtension: item.url.pathExtension) ?? .data)
            return NSWorkspace.shared.icon(for: type)
        }
    }

    private func label(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
}

/// 더 큰 파일이나 최신 파일이 반드시 남길 대상은 아니므로, 성공·경고색 대신 테마색으로 차이만 표시한다.
private final class ComparisonMark: NSStackView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        Theme.indicator.withAlphaComponent(dark ? 0.24 : 0.15).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }
}
