import AppKit
import DachsniffCore

/// 아이콘 보기·필름 띠의 칸 하나. 썸네일 요청을 붙잡고 있다가 재사용되면 취소한다.
final class FileIconItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("FileIconItem")

    private(set) var file: FileItem?
    private let itemView = FileIconItemView()

    /// 진행 중인 썸네일 요청. 바꾸거나 nil을 넣으면 이전 요청을 취소한다.
    var thumbnailRequest: ThumbnailRequest? {
        didSet {
            if oldValue !== thumbnailRequest { oldValue?.cancel() }
        }
    }

    override func loadView() {
        view = itemView
    }

    override var isSelected: Bool {
        didSet { updateSelection() }
    }

    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { updateSelection() }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumbnailRequest = nil
        file = nil
        itemView.image = nil
        itemView.isMenuTarget = false
        itemView.decoration = nil
    }

    func configure(_ file: FileItem, style: FileIconStyle, image: NSImage, isDimmed: Bool, isEmphasized: Bool) {
        self.file = file
        itemView.style = style
        itemView.name = file.name
        itemView.image = image
        itemView.isDimmed = isDimmed
        itemView.isEmphasized = isEmphasized
        updateSelection()
    }

    func setImage(_ image: NSImage) {
        itemView.image = image
    }

    func setEmphasized(_ emphasized: Bool) {
        itemView.isEmphasized = emphasized
    }

    func setDimmed(_ dimmed: Bool) {
        itemView.isDimmed = dimmed
    }

    func setMenuTarget(_ isTarget: Bool) {
        itemView.isMenuTarget = isTarget
    }

    /// 태그 점과 iCloud 상태(이름 첫 줄 앞뒤). nil이면 없음.
    func setDecoration(_ decoration: ItemDecoration?) {
        itemView.decoration = decoration
    }

    /// 이름 대신 도움말로 보여 줄 폴더(검색 결과). nil이면 이름 규칙을 따른다.
    func setLocation(_ location: String?) {
        itemView.location = location
    }

    /// 확인용(스냅샷).
    var decorationSummary: String { itemView.decorationSummary }

    /// 이름이 차지하는 영역(칸 좌표). 이름을 그리지 않으면 `.zero`.
    var labelFrame: NSRect { itemView.labelFrame }

    private func updateSelection() {
        itemView.isSelected = (isSelected && highlightState != .forDeselection) || highlightState == .forSelection
        itemView.isDropTarget = highlightState == .asDropTarget
    }
}

/// 아이콘(썸네일)과 그 아래 이름. Finder처럼 선택되면 아이콘 둘레에 회색 상자, 이름에 강조색 배경을 그린다.
final class FileIconItemView: NSView {
    var style = FileIconStyle.icon(size: 64, textSize: 12) {
        didSet { if style != oldValue { relayoutLabel() } }
    }
    var name = "" {
        didSet { if name != oldValue { relayoutLabel() } }
    }
    var image: NSImage? {
        get { imageView.image }
        set { imageView.image = newValue }
    }
    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            imageView.cell?.setAccessibilitySelected(isSelected)
            decorationStyleDidChange()
        }
    }
    var isEmphasized = false { didSet { if isEmphasized != oldValue { decorationStyleDidChange() } } }
    /// 이름 첫 줄 앞의 태그 점과 뒤의 iCloud 상태. 그만큼 이름 줄 폭이 줄어든다.
    var decoration: ItemDecoration? {
        didSet {
            guard decoration != oldValue else { return }
            decorations.apply(decoration)
            relayoutLabel()
        }
    }
    /// 검색 결과의 항목이 있는 폴더. 도움말로 보여 준다.
    var location: String? { didSet { if location != oldValue { updateToolTip() } } }
    var isMenuTarget = false { didSet { if isMenuTarget != oldValue { needsDisplay = true } } }
    var isDropTarget = false { didSet { if isDropTarget != oldValue { needsDisplay = true } } }
    /// 숨김·잘라낸 항목. 칸 자체의 alpha는 컬렉션 뷰가 배치 속성으로 덮어쓰므로 아이콘과 글자에 따로 적용한다.
    var isDimmed = false {
        didSet {
            guard isDimmed != oldValue else { return }
            imageView.alphaValue = isDimmed ? 0.5 : 1
            needsDisplay = true
        }
    }

    private let imageView = NSImageView()
    private let decorations = IconDecorationViews()
    private var lines: [String] = []
    private var lineWidths: [CGFloat] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        // Finder처럼 세로로 긴 상자 안의 사진·문서 썸네일은 바닥에 붙인다.
        imageView.imageAlignment = .alignBottom
        addSubview(imageView)
        decorations.install(in: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// 안쪽 이미지 뷰가 클릭을 가로채지 않게 칸 전체를 하나로 받는다.
    /// 마우스 입력은 응답자 체인(칸 → 항목 → 컬렉션 뷰)으로 컬렉션 뷰에 간다.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    // 다른 창에 놓으려 할 때 첫 클릭으로 그 창을 가리지 않도록 한다.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool {
        event.type == .leftMouseDown
    }

    var labelFrame: NSRect { style.labelFrame(in: bounds, lineWidths: displayWidths) }

    /// 줄마다 그리는 폭. 첫 줄은 앞뒤 장식을 포함한다.
    private var displayWidths: [CGFloat] {
        guard !lineWidths.isEmpty else { return [] }
        var widths = lineWidths
        widths[0] += decorations.leadingWidth + decorations.trailingWidth
        return widths
    }

    var decorationSummary: String { decorations.summary }

    override func layout() {
        super.layout()
        let box = style.boxFrame(in: bounds)
        imageView.frame = box.insetBy(dx: style.boxPadding, dy: style.boxPadding)
        guard let first = displayWidths.first else { return decorations.hide() }
        let lineTop = labelFrame.minY + FileIconStyle.labelPadding.height
        decorations.layout(lineX: ((bounds.width - first) / 2).rounded(), lineTop: lineTop,
                           lineHeight: style.lineHeight, textWidth: lineWidths[0])
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsLayout = true }
    }

    /// 이름을 줄로 나누고 줄마다의 폭을 잰다.
    private func relayoutLabel() {
        let font = style.font
        decorations.dotDiameter = max(7, (style.textSize * 0.72).rounded())
        let reserved = decorations.leadingWidth + decorations.trailingWidth
        lines = style.labelLines > 0
            ? NameLineBreaker.lines(for: name, font: font, width: max(24, style.labelTextWidth - reserved), maxLines: style.labelLines)
            : []
        lineWidths = lines.map { NameLineBreaker.width(of: $0, font: font) }
        updateToolTip()
        // 이름은 직접 그리므로 VoiceOver가 읽는 그림에 붙인다(Finder와 같다).
        imageView.cell?.setAccessibilityLabel(name)
        needsLayout = true
        needsDisplay = true
    }

    /// 위치가 없으면, 이름이 잘렸거나 보이지 않을 때 전체 이름을 도움말로 보여 준다.
    private func updateToolTip() {
        let hidesName = style.labelLines == 0 || lines.contains { $0.contains(NameLineBreaker.ellipsis) }
        toolTip = location ?? (hidesName ? name : nil)
    }

    // MARK: - 그리기

    override func draw(_ dirtyRect: NSRect) {
        let box = style.boxFrame(in: bounds)
        let radius = min(8, max(4, (style.boxSide * 0.06).rounded()))
        if isSelected {
            Theme.unemphasizedSelection.setFill()
            NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill()
        }
        if isMenuTarget || isDropTarget {
            let ring = NSBezierPath(roundedRect: box.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
            ring.lineWidth = 2
            Theme.accent.setStroke()
            ring.stroke()
        }
        drawLabel()
    }

    private func decorationStyleDidChange() {
        decorations.backgroundStyle = isSelected && isEmphasized ? .emphasized : .normal
        needsDisplay = true
    }

    private func drawLabel() {
        guard !lines.isEmpty else { return }
        let frame = labelFrame
        let emphasized = isSelected && isEmphasized
        if isSelected {
            (emphasized ? Theme.selection : Theme.unemphasizedSelection).setFill()
            NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4).fill()
        }
        let color = emphasized ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
        let attributes: [NSAttributedString.Key: Any] = [
            .font: style.font,
            .foregroundColor: isDimmed ? color.withAlphaComponent(0.5) : color,
        ]
        let widths = displayWidths
        for (index, line) in lines.enumerated() {
            let lead = index == 0 ? decorations.leadingWidth : 0
            let x = ((bounds.width - widths[index]) / 2).rounded() + lead
            let y = frame.minY + FileIconStyle.labelPadding.height + CGFloat(index) * style.lineHeight
            (line as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attributes)
        }
    }
}
