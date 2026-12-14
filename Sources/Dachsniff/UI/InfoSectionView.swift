import AppKit

/// 정보 창의 접을 수 있는 구역(예: "일반"). 펼침 상태는 앱이 실행되는 동안 구역별로 기억한다.
final class InfoSectionView: PanelSection {
    static let inset: CGFloat = 12
    /// 펼치거나 접은 뒤. 창 높이를 맞추는 데 쓴다.
    var onToggle: (() -> Void)?

    private static var collapsedKeys = Set<String>()

    private let key: String
    private let disclosure = NSButton()
    private let content: NSView

    init(title: String, key: String, content: NSView) {
        self.key = key
        self.content = content
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 8
        edgeInsets = NSEdgeInsets(top: 10, left: Self.inset, bottom: 10, right: Self.inset)

        disclosure.bezelStyle = .disclosure
        disclosure.setButtonType(.pushOnPushOff)
        disclosure.title = ""
        disclosure.target = self
        disclosure.action = #selector(toggle(_:))
        disclosure.setAccessibilityLabel(title)

        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        label.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggle(_:))))

        let header = NSStackView(views: [disclosure, label])
        header.spacing = 5
        addArrangedSubview(header)
        addArrangedSubview(content)
        content.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * Self.inset).isActive = true
        content.translatesAutoresizingMaskIntoConstraints = false
        setExpanded(!Self.collapsedKeys.contains(key))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    var isExpanded: Bool { !content.isHidden }

    private func setExpanded(_ expanded: Bool) {
        disclosure.state = expanded ? .on : .off
        content.isHidden = !expanded
        if expanded { Self.collapsedKeys.remove(key) } else { Self.collapsedKeys.insert(key) }
    }

    @objc private func toggle(_ sender: Any?) {
        // 단추는 눌릴 때 이미 상태를 바꿨으므로 라벨을 누른 경우만 뒤집는다.
        let expanded = (sender as? NSButton) === disclosure ? disclosure.state == .on : !isExpanded
        setExpanded(expanded)
        onToggle?()
    }
}

/// 정보 창의 라벨·값 줄을 만드는 도우미. Finder처럼 작은 글꼴에 오른쪽 정렬 라벨을 쓴다.
enum InfoForm {
    static let font = NSFont.systemFont(ofSize: 12)
    static let labelWidth: CGFloat = 78
    static let columnSpacing: CGFloat = 10
    static var width: CGFloat { labelWidth + columnSpacing + valueWidth }
    /// 값 칸 너비. 줄바꿈 라벨의 높이 계산에 쓴다.
    static let valueWidth: CGFloat = 230

    static func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = .secondaryLabelColor
        field.alignment = .right
        return field
    }

    /// 여러 줄로 감기고 선택해 복사할 수 있는 값.
    static func value(_ text: String = "") -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = font
        field.isSelectable = true
        field.preferredMaxLayoutWidth = valueWidth
        return field
    }

    static func checkbox(_ title: String, target: AnyObject, action: Selector) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: target, action: action)
        button.font = font
        button.controlSize = .small
        return button
    }

    /// 라벨·값 두 칸 격자. 라벨이 빈 문자열이면 값만 놓는다(체크 상자 줄).
    static func grid(_ rows: [(String, NSView)]) -> NSGridView {
        let grid = NSGridView(views: rows.map { [$0.0.isEmpty ? NSGridCell.emptyContentView : label($0.0), $0.1] })
        grid.rowSpacing = 6
        grid.columnSpacing = columnSpacing
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = labelWidth
        grid.translatesAutoresizingMaskIntoConstraints = false
        return grid
    }

    /// 값이 없을 때 쓰는 표시.
    static let placeholder = "--"

    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .short
        return formatter
    }()

    static func date(_ date: Date?) -> String {
        date.map(dateFormatter.string(from:)) ?? placeholder
    }
}
