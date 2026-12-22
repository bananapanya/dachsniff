import AppKit
import DachsniffCore

/// 비교할 폴더 하나: 어느 쪽인지, 폴더 이름과 경로, 다른 폴더를 고르는 단추. 폴더를 끌어다 놓아도 된다.
final class FolderCompareRootView: PanelSection {
    /// 단추를 눌렀을 때.
    var onChoose: (() -> Void)?
    /// 폴더를 끌어다 놓았을 때.
    var onDrop: ((URL) -> Void)?

    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private var url: URL?
    /// 폴더의 표시 이름과 아이콘이 늦게 읽히면 다시 그린다.
    private var observation: Observation?
    private var isDropTarget = false {
        didSet { if oldValue != isDropTarget { needsDisplay = true } }
    }

    init(side: FolderCompareSide) {
        super.init(frame: .zero)
        let sideLabel = NSTextField(labelWithString: FolderCompareText.name(of: side))
        sideLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        sideLabel.textColor = .secondaryLabelColor
        nameLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        for label in [nameLabel, pathLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        }
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.target = self
        button.action = #selector(choose(_:))
        button.setAccessibilityLabel("\(FolderCompareText.name(of: side)) 폴더 선택")

        let title = NSStackView(views: [sideLabel, nameLabel])
        title.spacing = 6
        let texts = NSStackView(views: [title, pathLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 1
        for view in [icon, texts, button] as [NSView] { addArrangedSubview(view) }
        orientation = .horizontal
        distribution = .fill
        spacing = 8
        edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 32),
            icon.heightAnchor.constraint(equalToConstant: 32),
        ])
        registerForDraggedTypes([.fileURL])
        observation = FolderDisplayCache.shared.observe { [weak self] path in
            guard let self, let url = self.url, FolderDisplayCache.matches(path, url) else { return }
            self.show(url)
        }
        show(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)는 지원하지 않습니다.") }

    func show(_ url: URL?) {
        self.url = url
        icon.image = url.map(FolderDisplayCache.shared.icon) ?? FolderDisplayCache.placeholderIcon
        icon.alphaValue = url == nil ? 0.4 : 1
        nameLabel.stringValue = url.map(FolderDisplayCache.shared.name) ?? "폴더를 선택하세요"
        nameLabel.textColor = url == nil ? .secondaryLabelColor : .labelColor
        pathLabel.stringValue = url.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "여기로 끌어다 놓아도 됩니다."
        pathLabel.toolTip = url?.path
        button.title = url == nil ? "선택…" : "변경…"
    }

    @objc private func choose(_ sender: Any?) { onChoose?() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isDropTarget else { return }
        Theme.accent.setStroke()
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 13, yRadius: 13)
        outline.lineWidth = 2
        outline.stroke()
    }

    // MARK: - 끌어다 놓기

    /// 끌어 온 것이 폴더 하나일 때만. 폴더인지는 URL의 표기로만 봐서 디스크를 읽지 않는다.
    private func folder(in info: NSDraggingInfo) -> URL? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              urls.count == 1, urls[0].hasDirectoryPath else { return nil }
        return urls[0]
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDropTarget = folder(in: sender) != nil
        return isDropTarget ? .link : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDropTarget ? .link : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { isDropTarget = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { isDropTarget = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = folder(in: sender) else { return false }
        onDrop?(url)
        return true
    }
}
