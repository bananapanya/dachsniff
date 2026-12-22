import AppKit
import DachsniffCore

/// 컬럼 보기 맨 끝의 미리보기 컬럼: 파일 하나의 그림, 이름, 종류·크기, 날짜 정보.
final class ColumnPreviewView: NSView {
    static let defaultWidth: CGFloat = 280

    private(set) var item: FileItem
    private let imageView = NSImageView()
    private var hasThumbnail = false
    private var request: ThumbnailRequest?
    private let nameLabel = NSTextField(wrappingLabelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let infoStack = NSStackView()
    private let formatter = FileDetailsFormatter()
    private static let imageSide: CGFloat = 200

    init(item: FileItem) {
        self.item = item
        super.init(frame: NSRect(x: 0, y: 0, width: Self.defaultWidth, height: 400))
        configure()
        load()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Theme.content.setFill()
        dirtyRect.fill()
    }

    /// 늦게 도착한 아이콘이 이미 표시한 썸네일을 덮지 않게 한다.
    func refreshIcon() {
        guard !hasThumbnail else { return }
        imageView.image = MetadataLookup.icons.icon(for: item)
    }

    /// 같은 파일의 내용이 바뀌었을 때. 새 그림과 정보가 올 때까지 앞의 것을 둔다.
    func update(_ item: FileItem) {
        self.item = item
        nameLabel.stringValue = item.name
        load()
    }

    private func configure() {
        refreshIcon()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        nameLabel.stringValue = item.name
        nameLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        nameLabel.alignment = .center
        nameLabel.maximumNumberOfLines = 3
        nameLabel.lineBreakMode = .byTruncatingMiddle
        subtitleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        subtitleLabel.stringValue = item.kind ?? ""

        infoStack.orientation = .vertical
        infoStack.alignment = .leading
        infoStack.spacing = 6

        let stack = NSStackView(views: [imageView, nameLabel, subtitleLabel, infoStack])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.setCustomSpacing(14, after: imageView)
        stack.setCustomSpacing(16, after: subtitleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -12),
            imageView.widthAnchor.constraint(lessThanOrEqualToConstant: Self.imageSide),
            imageView.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor),
            nameLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            subtitleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            infoStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        let preferred = imageView.widthAnchor.constraint(equalToConstant: Self.imageSide)
        preferred.priority = .defaultHigh
        preferred.isActive = true
    }

    private func load() {
        let side = Self.imageSide, item = item
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        request = FilePreviewImages.request(item, side: side, scale: scale) { [weak self] image in
            guard let self, self.item == item else { return }
            self.hasThumbnail = true
            self.imageView.image = image
        }
        FileDetailsLoader.load(item.url) { [weak self] details in
            guard let self, self.item == item, let details else { return }
            self.show(details)
        }
    }

    private func show(_ details: FileDetails) {
        subtitleLabel.stringValue = formatter.subtitle(details.info)
        infoStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let rows = formatter.rows(details)
        guard !rows.isEmpty else { return }
        let header = NSTextField(labelWithString: "정보")
        header.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        let separator = NSBox()
        separator.boxType = .separator
        let grid = FileDetailsGrid.make(rows)
        for view in [separator, header, grid] as [NSView] {
            infoStack.addArrangedSubview(view)
        }
        separator.widthAnchor.constraint(equalTo: infoStack.widthAnchor).isActive = true
        grid.widthAnchor.constraint(lessThanOrEqualTo: infoStack.widthAnchor).isActive = true
    }
}
