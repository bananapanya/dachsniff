import AppKit
import DachsniffCore

/// 탭 막대의 탭 하나: 폴더 아이콘과 이름, 마우스를 올리면 닫기 단추.
///
/// 누르면 선택하고, 끌면 탭 끌기를 시작한다(`+Drag.swift`, 놓는 곳은 탭 막대와 칸의 내용 영역). 가운데 단추로 누르면 닫는다.
final class TabItemView: NSView {
    /// 탭 끌기 형식. 값은 탭 id 문자열이다. 이 앱만 아는 형식이라 다른 앱은 받지 않는다.
    static let dragType = NSPasteboard.PasteboardType("local.dachsniff.tab")
    /// 끌고 있는 탭 뷰. 다른 칸·창에 놓아 원래 칸이 닫혀도 끌기가 끝날 때까지 뷰를 살려 둔다.
    static var draggingItem: TabItemView?

    static let contentCenterY: CGFloat = 20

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
            updateHover(animated: true)
            updateAppearance()
            onHoverChange?()
        }
    }
    /// 오른쪽 끝의 짧은 구분선. 옆 탭이 선택되었거나 마우스가 올라가 있으면 막대가 끈다.
    var showsTrailingSeparator = false {
        didSet { if showsTrailingSeparator != oldValue { needsDisplay = true } }
    }
    /// 활성 칸이면 선택된 탭에 강조색 점을 보일지. 칸이 하나뿐이면 막대가 끈다.
    var showsActivePaneIndicator = false {
        didSet { if showsActivePaneIndicator != oldValue { updateAppearance() } }
    }
    /// 파일을 끌고 이 탭 위를 지나는 중(놓으면 이 탭의 폴더로 들어간다).
    var isDropTarget = false {
        didSet { updateHover(animated: false); needsDisplay = true }
    }

    var isSelectedTab: Bool { isSelected }
    var isHoveredTab: Bool { isHovered }

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let closeButton = ToolbarButton(symbol: "xmark", label: "탭 닫기", pointSize: 8, weight: .bold, size: NSSize(width: 16, height: 16))
    private let activeDot = ActivePaneDot()
    private let hover = ChromeHoverView()
    /// 누른 위치(창 좌표). 조금 움직이면 끌기를 시작한다(`+Drag.swift`).
    var mouseDownPoint: NSPoint?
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
        guard self.url != url || self.isSelected != isSelected || self.isActivePane != isActivePane else { return }
        if self.url != url {
            self.url = url
            toolTip = url.path
            showDisplayInfo()
        }
        if self.isSelected != isSelected {
            self.isSelected = isSelected
            updateHover(animated: false)
        }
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
        needsLayout = true
        setAccessibilityLabel(title)
        closeButton.setAccessibilityLabel("\(title) 탭 닫기")
    }

    // MARK: - 뷰 구성

    private func configureSubviews() {
        hover.shape = { [weak self] in self?.tabPath }
        addSubview(hover)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        titleField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.usesSingleLineMode = true

        closeButton.shape = .circle
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.isHidden = true

        for view in [iconView, titleField, activeDot, closeButton] as [NSView] {
            addSubview(view)
        }
    }

    private func updateHover(animated: Bool) {
        ChromeMotion.showHover(hover, visible: isHovered && !isSelected && !isDropTarget, animated: animated)
    }

    private func updateAppearance() {
        // 칸이 여럿이면 비활성 칸의 선택된 탭은 한 단계 흐리게 둔다(어느 칸이 명령을 받는지 보이게).
        let isPrimary = isSelected && (isActivePane || !showsActivePaneIndicator)
        titleField.textColor = isPrimary || isHovered ? .labelColor : .secondaryLabelColor
        titleField.font = .systemFont(ofSize: 12, weight: isSelected ? .semibold : .regular)
        iconView.alphaValue = isSelected || isHovered ? 1 : 0.8
        needsLayout = true
        needsDisplay = true
    }

    // MARK: - 배치와 그리기

    override var isFlipped: Bool { true }

    static func selectionRect(in frame: NSRect) -> NSRect {
        NSRect(x: frame.minX + 2, y: frame.minY + contentCenterY - 14, width: max(0, frame.width - 4), height: 28)
    }

    var tabPath: NSBezierPath {
        let radius: CGFloat = ThemeManager.shared.usesGlassMaterial ? 14 : 10
        return NSBezierPath(roundedRect: Self.selectionRect(in: bounds), xRadius: radius, yRadius: radius)
    }

    override func layout() {
        super.layout()
        hover.frame = bounds
        let center = Self.contentCenterY
        let width = bounds.width
        let compact = width < 76
        let hasDot = isActivePane && isSelected && showsActivePaneIndicator && width >= 46
        activeDot.isHidden = !hasDot
        activeDot.frame = NSRect(x: width - 16, y: center - 3, width: 6, height: 6)

        // 좁은 탭에서는 닫기 단추를 아이콘과 바꿔 탭 옆으로 밀려나지 않게 한다.
        closeButton.isHidden = !isHovered || width < 22
        let leading: CGFloat = closeButton.isHidden || compact ? 10 : 30
        let trailing: CGFloat = hasDot ? 20 : 10
        let available = max(0, width - leading - trailing)
        let size = titleField.intrinsicContentSize
        // 수동 배치에서는 Auto Layout의 정렬 사각형 밖에 있는 셀 양끝 여백도 포함한다.
        let insets = titleField.alignmentRectInsets
        let naturalWidth = ceil(size.width + insets.left + insets.right)
        let titleWidth = available >= 41 ? min(naturalWidth, available - 21) : 0
        let labelWidth = titleWidth > 0 ? titleWidth + 21 : 16
        let left = min(max(leading, (width - labelWidth) / 2), width - trailing - labelWidth)
        let iconX = (available < 16 ? (width - 16) / 2 : left).rounded()
        iconView.isHidden = width < 20 || (compact && !closeButton.isHidden)
        iconView.frame = NSRect(x: iconX, y: center - 8, width: 16, height: 16)
        closeButton.frame = NSRect(x: compact ? iconX : 10, y: center - 8, width: 16, height: 16)
        titleField.isHidden = titleWidth == 0
        titleField.frame = NSRect(x: iconX + 21, y: (center - size.height / 2).rounded(), width: titleWidth, height: size.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        if isDropTarget {
            Theme.accent.withAlphaComponent(0.24).setFill()
            tabPath.fill()
        }
        if showsTrailingSeparator {
            Theme.separator.setFill()
            NSRect(x: bounds.maxX - 1, y: Self.contentCenterY - 6, width: 1, height: 12).fill()
        }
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        isHovered = false
        updateHover(animated: false)
    }

    /// 탭은 제목 줄 자리에 있어도 누르면 선택·끌기다(창을 옮기지 않는다).
    override var mouseDownCanMoveWindow: Bool { false }

    /// 가운데 단추 클릭으로 닫는다(Safari와 같다).
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 {
            onClose?()
        }
    }

    @objc private func closeClicked() {
        onClose?()
    }
}

private final class ActivePaneDot: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Theme.indicator.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
