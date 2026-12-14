import AppKit
import DachsniffCore

/// 칸 위의 탭 막대. 탭이 하나여도 늘 보인다(칸의 제목이자 탭을 끌어 놓을 자리).
///
/// 탭 순서와 선택은 모델이 정하고 `update`로 받는다. 사용자의 동작은 콜백으로만 알린다.
/// 끌어 놓기 받기는 `TabBarView+Drop.swift`(탭)와 `+FileDrop.swift`(파일)에 있다.
final class TabBarView: NSView {
    static let height: CGFloat = 36
    private static let maximumTabWidth: CGFloat = 204
    private static let addButtonSize = NSSize(width: 26, height: 26)
    /// 탭 무리 뒤와 새 탭 단추 사이.
    private static let addButtonGap: CGFloat = 4
    /// 탭 추가·닫기·순서 바꾸기 때 탭이 미끄러지는 시간.
    private static let animationDuration: TimeInterval = 0.18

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
    /// 바탕 하나만 이동한다. 글자·아이콘과 클릭 영역은 탭을 전환해도 제자리에 남는다.
    private let selection = ChromeSurface(style: .selection)
    private var lastSelectionID: UUID?
    private let addButton = ToolbarButton(symbol: "plus", label: "새 탭", pointSize: 11, weight: .medium, size: TabBarView.addButtonSize)
    private let layoutButton = TabMenuButton(symbol: "rectangle.split.2x1", label: "창 배치", makeMenu: TabMenuButton.layoutMenu)
    private let themeButton = TabMenuButton(symbol: "paintpalette", label: "테마와 재질", makeMenu: ThemeMenu.quickMenu)
    private(set) var updateButton: UpdateBadgeButton?
    var updateBadge: UpdateBadge? {
        didSet {
            guard updateBadge != oldValue else { return }
            updateButton?.removeFromSuperview()
            updateButton = updateBadge.map(UpdateBadgeButton.init)
            if let updateButton { addSubview(updateButton) }
            needsLayout = true
        }
    }
    let dropIndicator = TabDropIndicatorView()
    /// 다음 배치를 움직여 보일지(탭 목록이 바뀐 뒤). 첫 배치와 창 크기 변경은 움직이지 않는다.
    private var animatesNextLayout = false
    /// 막 생긴 탭(나타나며 흐려졌다 또렷해진다).
    private var appearingIDs: Set<UUID> = []
    private var lastLayoutSize: NSSize?
    /// 파일을 끌고 지나가는 탭(강조)과, 잠시 머물면 그 탭을 여는 타이머(스프링 로딩).
    weak var fileDropTab: TabItemView?
    var springLoadTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        selection.isHidden = true
        addSubview(selection)
        configureAddButton()
        addSubview(layoutButton)
        addSubview(themeButton)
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
        var remaining = Dictionary(uniqueKeysWithValues: itemViews.map { ($0.tabID, $0) })
        var added: [TabItemView] = []
        let views = tabs.map { tab -> TabItemView in
            let view: TabItemView
            if let existing = remaining.removeValue(forKey: tab.id) {
                view = existing
            } else {
                view = makeItemView(tabID: tab.id)
                added.append(view)
            }
            view.configure(url: tab.url, isSelected: tab.id == selectedID, isActivePane: isActivePane)
            return view
        }
        if lastLayoutSize != nil, !views.elementsEqual(itemViews, by: { $0 === $1 }) {
            animatesNextLayout = true
            appearingIDs = Set(added.map(\.tabID))
        }
        for view in remaining.values { view.removeFromSuperview() }
        for view in added {
            addSubview(view, positioned: .below, relativeTo: dropIndicator)
        }
        itemViews = views
        refreshTabDecorations()
        needsLayout = true
    }

    /// 탭 사이 구분선(선택·마우스가 올라간 탭 옆은 숨김)과 활성 칸 표시(칸이 여럿일 때만)를 맞춘다.
    private func refreshTabDecorations() {
        let showsActive = !isSolePane
        for (index, view) in itemViews.enumerated() {
            let next = index + 1 < itemViews.count ? itemViews[index + 1] : nil
            view.showsTrailingSeparator = next.map { !$0.isSelectedTab && !$0.isHoveredTab && !view.isSelectedTab && !view.isHoveredTab } ?? false
            view.showsActivePaneIndicator = showsActive
        }
    }

    /// 창에 칸이 하나뿐인지. 그때는 활성 칸 표시가 필요 없다.
    private var isSolePane: Bool {
        var ancestor = superview
        while let view = ancestor {
            if view is PaneSplitView { return false }
            ancestor = view.superview
        }
        return true
    }

    // MARK: - 뷰 구성

    private func makeItemView(tabID: UUID) -> TabItemView {
        let view = TabItemView(tabID: tabID)
        view.onSelect = { [weak self] in self?.onSelectTab?(tabID) }
        view.onClose = { [weak self] in self?.onCloseTab?(tabID) }
        view.onHoverChange = { [weak self] in self?.refreshTabDecorations() }
        return view
    }

    private func configureAddButton() {
        addButton.shape = .circle
        addButton.toolTip = "새 탭 (⌘T)"
        addButton.target = self
        addButton.action = #selector(addClicked)
        addSubview(addButton)
    }

    private func configureDropIndicator() {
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
        let inset = max(8, windowButtonInset)
        var available = max(bounds.width - inset - Self.addButtonGap - Self.addButtonSize.width - 10, 0)
        let count = CGFloat(max(itemViews.count, 1))
        // 탭이 좁아지면 같은 명령이 있는 메인 메뉴를 남기고 바로 가기 단추부터 접는다.
        var right = bounds.maxX - 10
        if let updateButton {
            let space = updateButton.place(right: right, available: available, tabs: count)
            right -= space
            available -= space
        }
        for button in [layoutButton, themeButton] {
            button.isHidden = available < count * 100 + 36 || (button === themeButton && !isSolePane)
            guard !button.isHidden else { continue }
            let size = button.intrinsicContentSize
            right -= size.width
            button.frame = NSRect(x: right, y: TabItemView.contentCenterY - size.height / 2, width: size.width, height: size.height)
            right -= 4
            available -= size.width + 4
        }
        let width = min(Self.maximumTabWidth, (available / count).rounded(.down))
        let frames = itemViews.indices.map { NSRect(x: inset + CGFloat($0) * width, y: 0, width: width, height: bounds.height) }
        let addX = inset + CGFloat(itemViews.count) * width + Self.addButtonGap
        let addFrame = NSRect(
            x: addX, y: TabItemView.contentCenterY - Self.addButtonSize.height / 2,
            width: Self.addButtonSize.width, height: Self.addButtonSize.height)

        // 창 크기를 바꾸는 중이거나 처음 배치할 때는 움직이지 않는다.
        let canAnimate = lastLayoutSize == bounds.size && ChromeMotion.isEnabled(in: self)
        let animate = animatesNextLayout && canAnimate
        let selected = itemViews.firstIndex { $0.isSelectedTab }
        let selectedFrame = selected.map { TabItemView.selectionRect(in: frames[$0]) } ?? .zero
        let selectedID = selected.map { itemViews[$0].tabID }
        let movesWithTab = animate && selectedID == lastSelectionID
        selection.isHidden = selected == nil
        if !canAnimate || animatesNextLayout { ChromeMotion.stop(selection) }
        if !movesWithTab {
            let slide = canAnimate && !animatesNextLayout && lastSelectionID != nil && selectedID != lastSelectionID
                && fileDropTab == nil && TabItemView.draggingItem == nil
            ChromeMotion.place(selection, at: selectedFrame, animated: slide)
        }
        lastSelectionID = selectedID
        let appearing = appearingIDs
        animatesNextLayout = false
        appearingIDs = []
        lastLayoutSize = bounds.size
        // 칸이 분할되거나 합쳐지면 칸 크기가 바뀌어 여기로 온다. 활성 칸 표시를 다시 정한다.
        refreshTabDecorations()
        guard animate else {
            for (view, frame) in zip(itemViews, frames) {
                view.frame = frame
                view.alphaValue = 1
            }
            addButton.frame = addFrame
            return
        }
        for (view, frame) in zip(itemViews, frames) where appearing.contains(view.tabID) {
            view.frame = frame
            view.alphaValue = 0
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.animationDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.75, 0.22, 1)
            if movesWithTab { selection.animator().frame = selectedFrame }
            for (view, frame) in zip(itemViews, frames) {
                view.animator().frame = frame
                view.animator().alphaValue = 1
            }
            addButton.animator().frame = addFrame
        }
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
        let theme = ThemeManager.shared
        Theme.drawChrome(in: bounds, theme: theme.themeID, color: theme.color)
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
        ChromeMotion.stop(selection)
        needsLayout = true
    }
}
