import AppKit
import FinderPlusCore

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
    /// 이 창의 탭인지. 다른 창의 탭은 받지 않는다.
    var canAcceptTab: ((UUID) -> Bool)?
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
        let available = max(bounds.width - Self.addButtonWidth, 0)
        let count = CGFloat(max(itemViews.count, 1))
        let width = min(Self.maximumTabWidth, (available / count).rounded(.down))
        for (index, view) in itemViews.enumerated() {
            // 선택된 탭은 아래 경계선을 덮어 내용과 이어 보이게 한다.
            view.frame = NSRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
        }
        let addX = CGFloat(itemViews.count) * width
        addButton.frame = NSRect(x: addX, y: 0, width: Self.addButtonWidth, height: bounds.height - 1)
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

    /// 빈 곳을 두 번 누르면 새 탭(Safari와 같다).
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onNewTab?()
        }
    }
}
