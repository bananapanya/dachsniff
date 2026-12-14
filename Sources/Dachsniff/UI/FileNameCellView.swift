import AppKit
import DachsniffCore

/// 목록·컬럼 보기의 이름 칸 끝에 붙는 장식: 태그 점과 iCloud 상태. 장식이 없으면 자리를 차지하지 않는다.
///
/// 이름 칸(입력란)은 그 자리 이름 변경에도 쓰이므로 이름 오른쪽에 붙이지 않고 칸의 끝에 둔다(장식이 있으면 그만큼 이름이 줄어든다).
final class ItemDecorationStack: NSStackView {
    let dots = TagDotsView()
    let badge = CloudStatusBadgeView()

    init(dotDiameter: CGFloat = 10) {
        super.init(frame: .zero)
        dots.dotDiameter = dotDiameter
        orientation = .horizontal
        spacing = 3
        detachesHiddenViews = true
        setHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addArrangedSubview(dots)
        addArrangedSubview(badge)
        badge.widthAnchor.constraint(equalToConstant: CloudStatusBadgeView.size.width).isActive = true
        badge.heightAnchor.constraint(equalToConstant: CloudStatusBadgeView.size.height).isActive = true
        // 장식이 모두 숨으면 너비 0으로 접힌다.
        let collapse = widthAnchor.constraint(equalToConstant: 0)
        collapse.priority = .init(1)
        collapse.isActive = true
        apply(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    /// nil이면(아직 읽지 않음) 비운다.
    func apply(_ decoration: ItemDecoration?) {
        let decoration = decoration ?? .empty
        dots.tags = decoration.tags
        dots.isHidden = TagCatalog.dotColors(for: decoration.tags).isEmpty
        badge.info = decoration.cloud
        badge.isHidden = !badge.hasBadge
    }

    /// 선택된 행에서 흰 테두리·흰 기호로 그린다.
    var backgroundStyle: NSView.BackgroundStyle = .normal {
        didSet {
            dots.backgroundStyle = backgroundStyle
            badge.backgroundStyle = backgroundStyle
        }
    }

    /// 확인용(스냅샷): "점 빨강,파랑 · 구름 notDownloaded" 꼴.
    var summary: String {
        var parts: [String] = []
        if !dots.isHidden { parts.append("점 " + TagCatalog.dotColors(for: dots.tags).map { "\($0)" }.joined(separator: ",")) }
        if !badge.isHidden { parts.append("구름 \(badge.info.state)") }
        return parts.joined(separator: " · ")
    }
}

/// 목록 보기의 이름 칸: 아이콘, 이름, 끝의 장식.
final class FileNameCellView: NSTableCellView {
    let decorationStack = ItemDecorationStack()
    var iconLeading: NSLayoutConstraint?
    private var toggle: (() -> Void)?
    private lazy var disclosure: NSButton = {
        let button = NSButton(title: "", target: self, action: #selector(toggleFolder))
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.refusesFirstResponder = true
        button.contentTintColor = .secondaryLabelColor
        addSubview(button)
        if let icon = imageView {
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 16),
                button.heightAnchor.constraint(equalToConstant: 16),
                button.centerYAnchor.constraint(equalTo: centerYAnchor),
                button.trailingAnchor.constraint(equalTo: icon.leadingAnchor, constant: -1)
            ])
        }
        return button
    }()

    func setTree(depth: Int, expanded: Bool, enabled: Bool, toggle: (() -> Void)?) {
        self.toggle = toggle
        iconLeading?.constant = enabled ? CGFloat(19 + depth * 16) : 2
        disclosure.isHidden = toggle == nil
        if toggle != nil {
            let title = expanded ? "접기" : "펼치기"
            disclosure.image = NSImage(systemSymbolName: expanded ? "chevron.down" : "chevron.right", accessibilityDescription: title)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            disclosure.toolTip = title
        }
    }

    @objc private func toggleFolder() { toggle?() }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { decorationStack.backgroundStyle = backgroundStyle }
    }
}
