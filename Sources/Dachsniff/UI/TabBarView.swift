import AppKit
import DachsniffCore

/// 칸 위의 탭 막대. 탭이 하나여도 늘 보인다(칸의 제목이자 탭을 끌어 놓을 자리).
///
/// 탭 순서와 선택은 모델이 정하고 `update`로 받는다. 사용자의 동작은 콜백으로만 알린다.
/// 끌어 놓기 받기는 `TabBarView+Drop.swift`(탭)와 `+FileDrop.swift`(파일)에 있다.
final class TabBarView: NSView {
    static let height: CGFloat = 28
    private static let maximumTabWidth: CGFloat = 240
    private static let addButtonWidth: CGFloat = 28

    var onSelectTab: ((UUID) -> Void)?
    var onCloseTab: ((UUID) -> Void)?
    var onNewTab: (() -> Void)?
    /// 탭을 놓았을 때: 탭 id와 탭 사이 위치(0...탭 수, 끌고 있는 탭도 센다).
    var onDropTab: ((UUID, Int) -> Void)?
    /// 받을 수 있는 탭인지(이 창의 탭, 또는 옮겨 올 수 있는 다른 창의 탭).
    var canAcceptTab: ((UUID) -> Bool)?
    /// 탭의 오른쪽 클릭 메뉴.
    var menuForTab: ((UUID) -> NSMenu?)?
    /// 탭 위에 파일을 놓았을 때: 놓은 파일, 탭 id, 복사·이동. 넣을 폴더는 그 탭의 폴더다.
    var onDropFiles: ((_ urls: [URL], _ tabID: UUID, _ intent: TransferIntent) -> Void)?

    private(set) var itemViews: [TabItemView] = []
    private let addButton = NSButton()
    let dropIndicator = NSView()
    /// 파일을 끌고 지나가는 탭(강조)과, 잠시 머물면 그 탭을 여는 타이머(스프링 로딩).
    weak var fileDropTab: TabItemView?
    var springLoadTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureAddButton()
        configureDropIndicator()
        registerForDraggedTypes([TabItemView.dragType, .fileURL])
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel("탭")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    // MARK: - 외부 인터페이스

    /// 탭 목록을 반영한다. 같은 id의 탭 뷰는 다시 쓴다(끌기 중인 뷰가 사라지지 않게).
    func update(tabs: [PaneTab], selectedID: UUID, isActivePane: Bool) {
        let existing = Dictionary(uniqueKeysWithValues: itemViews.map { ($0.tabID, $0) })
        let views = tabs.map { tab -> TabItemView in
            let view = existing[tab.id] ?? makeItemView(tabID: tab.id)
            view.configure(url: tab.url, isSelected: tab.id == selectedID, isActivePane: isActivePane)
            return view
        }
        for view in itemViews where !views.contains(where: { $0 === view }) {
            view.removeFromSuperview()
        }
        for view in views where view.superview !== self {
            addSubview(view, positioned: .below, relativeTo: dropIndicator)
        }
        itemViews = views
        needsLayout = true
    }

    // MARK: - 뷰 구성

    private func makeItemView(tabID: UUID) -> TabItemView {
        let view = TabItemView(tabID: tabID)
        view.onSelect = { [weak self] in self?.onSelectTab?(tabID) }
        view.onClose = { [weak self] in self?.onCloseTab?(tabID) }
        return view
    }

    private func configureAddButton() {
        addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "새 탭")
        addButton.isBordered = false
        addButton.bezelStyle = .regularSquare
        addButton.imageScaling = .scaleProportionallyDown
        addButton.contentTintColor = .secondaryLabelColor
        addButton.toolTip = "새 탭"
        addButton.target = self
        addButton.action = #selector(addClicked)
        addSubview(addButton)
    }

    private func configureDropIndicator() {
        dropIndicator.wantsLayer = true
        dropIndicator.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        dropIndicator.isHidden = true
        addSubview(dropIndicator)
    }

    @objc private func addClicked() {
        onNewTab?()
    }

    // MARK: - 배치와 그리기

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let inset = windowButtonInset
        let available = max(bounds.width - inset - Self.addButtonWidth, 0)
        let count = CGFloat(max(itemViews.count, 1))
        let width = min(Self.maximumTabWidth, (available / count).rounded(.down))
        for (index, view) in itemViews.enumerated() {
            // 선택된 탭은 아래 경계선을 덮어 내용과 이어 보이게 한다.
            view.frame = NSRect(x: inset + CGFloat(index) * width, y: 0, width: width, height: bounds.height)
        }
        let addX = inset + CGFloat(itemViews.count) * width
        addButton.frame = NSRect(x: addX, y: 0, width: Self.addButtonWidth, height: bounds.height - 1)
    }

    /// 제목 줄 자리에 놓인 탭 막대가 창 왼쪽 위의 닫기·최소화·확대 단추와 겹치면 그만큼 탭을 오른쪽으로 민다
    /// (사이드바를 접어 맨 왼쪽 칸이 창 가장자리에 닿을 때). 전체 화면에서는 단추가 숨으므로 밀지 않는다.
    private var windowButtonInset: CGFloat {
        guard let window, !window.styleMask.contains(.fullScreen),
              let zoom = window.standardWindowButton(.zoomButton), !zoom.isHidden, let superview = zoom.superview else { return 0 }
        let buttons = superview.convert(zoom.frame, to: nil)
        let bar = convert(bounds, to: nil)
        guard bar.maxY > buttons.minY, bar.minY < buttons.maxY, bar.minX < buttons.maxX else { return 0 }
        return buttons.maxX + 10 - bar.minX
    }

    /// 제목 줄 자리(창 맨 위)에 있는지. 이때 빈 곳을 끌면 창이 움직인다.
    private var isInTitlebarArea: Bool {
        guard let window, window.styleMask.contains(.fullSizeContentView), let content = window.contentView else { return false }
        let bar = convert(bounds, to: nil)
        return bar.maxY >= content.frame.maxY - 1
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.height)
    }

    /// 창 이동은 `mouseDown`에서 직접 한다(시스템에 맡기면 두 번 누르기가 창 확대가 된다).
    override var mouseDownCanMoveWindow: Bool { false }

    /// 뒤에 있는 창도 빈 곳을 한 번 눌러 끌 수 있게 첫 클릭을 받는다(제목 줄과 같다).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 빈 곳을 두 번 누르면 새 탭(Safari와 같다). 제목 줄 자리의 탭 막대는 빈 곳을 끌면 창을 옮긴다.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onNewTab?()
        } else if isInTitlebarArea {
            window?.performDrag(with: event)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
    }
}
