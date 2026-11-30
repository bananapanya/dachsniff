import AppKit
import FinderPlusCore

/// 퀵서치 결과 칸에 보일 문자열.
struct QuickSearchResultFormatter {
    private static let placeholder = "--"

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// 이름에서 검색어와 맞은 부분을 굵게 한다. 선택된 행에서는 `color`를 흰색 계열로 준다.
    func name(_ name: String, highlighting text: String, color: NSColor = .labelColor) -> NSAttributedString {
        let size = NSFont.systemFontSize
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let result = NSMutableAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: size),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ])
        for range in NameMatchRanges.ranges(of: text, in: name) {
            result.addAttribute(.font, value: NSFont.systemFont(ofSize: size, weight: .bold), range: range)
        }
        return result
    }

    /// 상위 폴더 경로. 홈 아래는 `~`로 줄인다.
    func location(of hit: SearchHit) -> String {
        let parent = (hit.path as NSString).deletingLastPathComponent
        return (parent as NSString).abbreviatingWithTildeInPath
    }

    func size(of hit: SearchHit) -> String {
        hit.isDirectory ? Self.placeholder : sizeFormatter.string(fromByteCount: hit.size)
    }

    func modified(_ hit: SearchHit) -> String {
        hit.modificationDate.timeIntervalSince1970 > 0 ? dateFormatter.string(from: hit.modificationDate) : Self.placeholder
    }
}

/// 이름 칸. 선택 행(강조 배경)에서도 맞은 부분 강조가 읽히도록 배경에 따라 글자색을 다시 정한다.
final class QuickSearchNameCellView: NSTableCellView {
    private var name = ""
    private var highlight = ""
    private let formatter: QuickSearchResultFormatter

    init(identifier: NSUserInterfaceItemIdentifier, formatter: QuickSearchResultFormatter) {
        self.formatter = formatter
        super.init(frame: .zero)
        self.identifier = identifier
        let icon = NSImageView()
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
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
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(name: String, highlighting text: String, icon: NSImage?) {
        self.name = name
        highlight = text
        imageView?.image = icon
        render()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { render() }
    }

    private func render() {
        let color: NSColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : .labelColor
        textField?.attributedStringValue = formatter.name(name, highlighting: highlight, color: color)
    }
}
