import AppKit
import DachsniffCore

/// 탭 막대의 탭 하나: 폴더 아이콘과 이름, 마우스를 올리면 닫기 단추.
///
/// 누르면 선택하고, 끌면 탭 끌기를 시작한다(놓는 곳은 `TabBarView`가 받는다). 가운데 단추로 누르면 닫는다.
final class TabItemView: NSView {
    /// 탭 끌기 형식. 값은 탭 id 문자열이다. 앱 밖으로는 끌 수 없다.
    static let dragType = NSPasteboard.PasteboardType("local.dachsniff.tab")
    /// 끌고 있는 탭 뷰. 다른 칸에 놓아 원래 칸이 닫혀도 끌기가 끝날 때까지 뷰를 살려 둔다.
    private static var draggingItem: TabItemView?

    /// 탭 모양의 위쪽 끝(막대 위에서 조금 내려와 떠 보인다)과 내용의 세로 가운데.
    /// 가운데는 제목 줄 자리에 있을 때 창 왼쪽 위 단추(가운데 약 14pt)와 맞도록 모양의 가운데보다 조금 위다.
    static let shapeTop: CGFloat = 3
    static let contentCenterY: CGFloat = 15

    let tabID: UUID
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    /// 마우스가 들어오거나 나갔을 때(막대가 옆 구분선을 다시 정한다).
    var onHoverChange: (() -> Void)?

    private(set) var url: URL?
    private var isSelected = false
    private var isActivePane = false
    private var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            updateAppearance()
            onHoverChange?()
        }
    }
    /// 오른쪽 끝의 짧은 구분선. 옆 탭이 선택되었거나 마우스가 올라가 있으면 막대가 끈다.
    var showsTrailingSeparator = false {
        didSet { if showsTrailingSeparator != oldValue { needsDisplay = true } }
    }
    /// 활성 칸이면 선택된 탭 위에 강조색 띠를 그릴지. 칸이 하나뿐이면 막대가 끈다.
    var showsActivePaneIndicator = false {
        didSet { if showsActivePaneIndicator != oldValue { updateAppearance() } }
    }
    /// 파일을 끌고 이 탭 위를 지나는 중(놓으면 이 탭의 폴더로 들어간다).
    var isDropTarget = false {
        didSet { needsDisplay = true }
    }

    var isSelectedTab: Bool { isSelected }
    var isHoveredTab: Bool { isHovered }

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let closeButton = ToolbarButton(symbol: "xmark", label: "탭 닫기", pointSize: 8, weight: .bold, size: NSSize(width: 16, height: 16))
    private let label = NSStackView()
    /// 닫기 단추가 보일 때만 이름이 단추 오른쪽으로 비킨다. 평소에는 좁은 탭에서도 이름을 더 보여 준다.
    private lazy var leadingWithoutClose = label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 10)
    private lazy var leadingWithClose = label.leadingAnchor.constraint(greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 4)
    private var mouseDownPoint: NSPoint?
    private let displayCache = FolderDisplayCache.shared
    private var displayObservation: Observation?

    init(tabID: UUID) {
        self.tabID = tabID
        super.init(frame: .zero)
        configureSubviews()
        displayObservation = displayCache.observe { [weak self] path in
            guard let self, let url = self.url, FolderDisplayCache.matches(path, url) else { return }
            self.showDisplayInfo()
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    // MARK: - 외부 인터페이스

    func configure(url: URL, isSelected: Bool, isActivePane: Bool) {
        if self.url != url {
            self.url = url
            toolTip = url.path
            showDisplayInfo()
        }
        self.isSelected = isSelected
        self.isActivePane = isActivePane
        setAccessibilityValue(isSelected ? 1 : 0)
        updateAppearance()
    }

    /// 이름·아이콘은 백그라운드에서 읽은 것을 쓴다(끊긴 네트워크 폴더를 보던 탭을 복원해도 멈추지 않게).
    /// 아직 없으면 자리 표시로 그리고, 읽히면 `displayObservation`이 다시 부른다.
    private func showDisplayInfo() {
        guard let url else { return }
        let title = displayCache.name(for: url)
        titleField.stringValue = title
        iconView.image = displayCache.icon(for: url)
        setAccessibilityLabel(title)
        closeButton.setAccessibilityLabel("\(title) 탭 닫기")
    }

    // MARK: - 뷰 구성

    private func configureSubviews() {
        iconView.imageScaling = .scaleProportionallyUpOrDown
        titleField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        closeButton.shape = .circle
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.isHidden = true

        label.setViews([iconView, titleField], in: .leading)
        label.orientation = .horizontal
        label.spacing = 5

        for view in [label, closeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let centered = label.centerXAnchor.constraint(equalTo: centerXAnchor)
        centered.priority = .defaultHigh
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            closeButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            closeButton.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.contentCenterY),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),
            centered,
            label.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.contentCenterY),
            leadingWithoutClose,
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
        ])
    }

    private func updateAppearance() {
        closeButton.isHidden = !isHovered
        leadingWithoutClose.isActive = !isHovered
        leadingWithClose.isActive = isHovered
        // 칸이 여럿이면 비활성 칸의 선택된 탭은 한 단계 흐리게 둔다(어느 칸이 명령을 받는지 보이게).
        let isPrimary = isSelected && (isActivePane || !showsActivePaneIndicator)
        titleField.textColor = isPrimary || isHovered ? .labelColor : .secondaryLabelColor
        titleField.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: isSelected ? .medium : .regular)
        iconView.alphaValue = isSelected || isHovered ? 1 : 0.8
        needsDisplay = true
    }

    // MARK: - 그리기

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            drawSelectedShape()
        } else if isHovered {
            Theme.hover.setFill()
            hoverPath.fill()
        }
        if isDropTarget {
            Theme.accent.withAlphaComponent(0.22).setFill()
            (isSelected ? selectedPath(closed: true) : hoverPath).fill()
        }
        if showsTrailingSeparator {
            Theme.separator.setFill()
            NSRect(x: bounds.maxX - 1, y: Self.contentCenterY - 7, width: 1, height: 14).fill()
        }
    }

    private var hoverPath: NSBezierPath { TabShape.hoverPath(in: bounds, top: Self.shapeTop) }

    private func selectedPath(closed: Bool) -> NSBezierPath {
        TabShape.selectedPath(in: bounds, top: Self.shapeTop, closed: closed)
    }

    private func drawSelectedShape() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // 칸이 여럿일 때 활성 칸의 선택된 탭 위쪽에 강조색 띠: 어느 칸이 명령을 받는지 보여 준다.
        TabShape.drawSelected(in: bounds, top: Self.shapeTop, isDark: isDark, showsAccent: isActivePane && showsActivePaneIndicator)
    }

    // MARK: - 마우스

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    /// 탭은 제목 줄 자리에 있어도 누르면 선택·끌기다(창을 옮기지 않는다).
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        onSelect?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        mouseDownPoint = nil
        beginTabDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
    }

    /// 가운데 단추 클릭으로 닫는다(Safari와 같다).
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 {
            onClose?()
        }
    }

    @objc private func closeClicked() {
        onClose?()
    }

    private func beginTabDrag(with event: NSEvent) {
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(tabID.uuidString, forType: Self.dragType)
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        draggingItem.setDraggingFrame(bounds, contents: snapshotImage())
        Self.draggingItem = self
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    private func snapshotImage() -> NSImage {
        let image = NSImage(size: bounds.size)
        if let bitmap = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: bitmap)
            image.addRepresentation(bitmap)
        }
        return image
    }
}

// MARK: - NSDraggingSource

extension TabItemView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Self.draggingItem = nil
    }
}
