import AppKit
import FinderPlusCore

/// "태그…"로 여는 작은 편집 화면. 위 칸에는 모든 항목에 있는 태그가 토큰으로 보이고(입력해 새 태그를 만든다),
/// 아래에는 고를 수 있는 태그가 체크 상자로 보인다(일부 항목에만 있으면 혼합 상태).
final class TagEditorViewController: NSViewController {
    private let urls: [URL]
    private let center: TagCenter
    private let tokens = TagTokenFieldController()
    private let list = NSStackView()
    private let status = NSTextField(labelWithString: "태그를 읽는 중…")
    private var selection = TagSelection([])
    private var customTagsObservation: Observation?

    init(urls: [URL], center: TagCenter) {
        self.urls = urls
        self.center = center
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override func loadView() {
        tokens.knownTags = { [center] in center.knownTags }
        tokens.onChange = { [weak self] added, removed in self?.apply(adding: added, removing: removed) }

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 2
        list.edgeInsets = NSEdgeInsets(top: 4, left: 2, bottom: 4, right: 2)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        let document = TopAlignedDocumentView(content: list)
        scroll.documentView = document
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
        ])

        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [tokens.tokenField, separator(), scroll, status])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 10, right: 12)
        for view in [tokens.tokenField, scroll] as [NSView] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        }
        NSLayoutConstraint.activate([
            stack.widthAnchor.constraint(equalToConstant: 260),
            scroll.heightAnchor.constraint(equalToConstant: 220),
            tokens.tokenField.heightAnchor.constraint(greaterThanOrEqualToConstant: 22),
        ])
        view = stack
        customTagsObservation = center.customTags.observe { [weak self] _ in self?.rebuildList() }
        rebuildList()
        reload()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(tokens.tokenField)
    }

    // MARK: - 상태

    private func reload() {
        center.loadSelection(urls) { [weak self] in self?.show($0) }
    }

    private func show(_ selection: TagSelection) {
        self.selection = selection
        tokens.setTags(selection.commonTags)
        status.stringValue = urls.count == 1 ? "이름을 입력해 새 태그를 만들 수 있습니다." : "선택한 항목 \(urls.count)개에 적용됩니다."
        rebuildList()
    }

    private func apply(adding added: [FinderTag], removing removed: [FinderTag]) {
        center.apply(adding: added, removing: removed, to: urls, errorWindow: nil) { [weak self] in self?.show($0) }
    }

    // MARK: - 목록

    private func rebuildList() {
        let available = TagCatalog.available(custom: center.customTags.tags, inSelection: selection.allTags)
        list.setViews(available.map(makeRow), in: .top)
    }

    private func makeRow(_ tag: FinderTag) -> NSView {
        let button = TagCheckbox(tag: tag)
        button.allowsMixedState = true
        button.attributedTitle = Self.title(for: tag)
        switch selection.state(of: tag) {
        case .all: button.state = .on
        case .mixed: button.state = .mixed
        case .none: button.state = .off
        }
        button.isEnabled = !selection.isEmpty || urls.isEmpty
        button.target = self
        button.action = #selector(toggle(_:))
        return button
    }

    @objc private func toggle(_ sender: TagCheckbox) {
        // 단추가 스스로 돌린 상태 대신 실제 선택 상태로 판단한다(혼합 → 모두에 더하기).
        center.toggle(sender.finderTag, on: urls, current: selection.state(of: sender.finderTag)) { [weak self] in self?.show($0) }
    }

    private static func title(for tag: FinderTag) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = tag.color.dotImage(diameter: 11)
        attachment.bounds = NSRect(x: 0, y: -1, width: 11, height: 11)
        let title = NSMutableAttributedString(attachment: attachment)
        title.append(NSAttributedString(string: "  " + tag.name, attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]))
        return title
    }

    private func separator() -> NSView {
        let box = NSBox()
        box.boxType = .separator
        return box
    }
}

/// 체크 상자에 태그를 붙여 둔다. `NSView.tag`(Int)와 겹치지 않게 `finderTag`라 부른다.
private final class TagCheckbox: NSButton {
    let finderTag: FinderTag

    init(tag: FinderTag) {
        finderTag = tag
        super.init(frame: .zero)
        setButtonType(.switch)
        setAccessibilityLabel(tag.name)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }
}

/// 스크롤 뷰의 문서 뷰. 내용이 위에서부터 쌓이도록 뒤집혀 있고, 높이는 내용에 맞춘다.
final class TopAlignedDocumentView: NSView {
    override var isFlipped: Bool { true }

    init(content: NSView) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }
}
