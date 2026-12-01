import AppKit

/// 창의 가장 바깥 분할: 왼쪽 사이드바와 오른쪽 칸 영역.
/// 사이드바는 너비를 끌어 바꿀 수 있고 접을 수 있다.
final class WindowSplitViewController: NSSplitViewController {
    static let defaultSidebarWidth: CGFloat = 200
    private static let sidebarWidthRange: ClosedRange<CGFloat> = 140...400

    /// 사이드바 너비나 표시 여부가 바뀌었을 때(사용자가 끌었거나 접었을 때).
    var onSidebarChange: (() -> Void)?

    private let sidebarItem: NSSplitViewItem
    private let contentItem: NSSplitViewItem
    /// 접혀 있을 때도 저장할 수 있게 마지막으로 펼쳐져 있던 너비를 기억한다.
    private var lastSidebarWidth: CGFloat

    init(sidebar: NSViewController, content: NSViewController, sidebarWidth: CGFloat?, isSidebarVisible: Bool) {
        sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        contentItem = NSSplitViewItem(viewController: content)
        lastSidebarWidth = Self.clamped(sidebarWidth ?? Self.defaultSidebarWidth)
        super.init(nibName: nil, bundle: nil)

        sidebarItem.minimumThickness = Self.sidebarWidthRange.lowerBound
        sidebarItem.maximumThickness = Self.sidebarWidthRange.upperBound
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = !isSidebarVisible
        sidebarItem.holdingPriority = NSLayoutConstraint.Priority(260)
        contentItem.minimumThickness = PaneSplitView.minimumPaneWidth
        // 분할 뷰는 처음 넣을 때의 뷰 너비를 시작 위치로 쓴다.
        sidebar.view.setFrameSize(NSSize(width: lastSidebarWidth, height: sidebar.view.frame.height))
        addSplitViewItem(sidebarItem)
        addSplitViewItem(contentItem)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.autosaveName = nil
    }

    // MARK: - 외부 인터페이스

    var isSidebarVisible: Bool { !sidebarItem.isCollapsed }

    /// 저장할 사이드바 너비. 접혀 있으면 마지막으로 펼쳐져 있던 너비.
    var sidebarWidth: CGFloat {
        rememberSidebarWidth()
        return lastSidebarWidth
    }

    /// 사이드바를 접거나 편다(⌃⌘S).
    func toggleSidebarVisibility() {
        rememberSidebarWidth()
        sidebarItem.animator().isCollapsed.toggle()
        onSidebarChange?()
    }

    private func rememberSidebarWidth() {
        guard isSidebarVisible else { return }
        let width = sidebarItem.viewController.view.frame.width
        if width > 0 {
            lastSidebarWidth = Self.clamped(width)
        }
    }

    // MARK: - NSSplitViewDelegate

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        guard notification.userInfo?["NSSplitViewDividerIndex"] != nil else { return }
        rememberSidebarWidth()
        onSidebarChange?()
    }

    private static func clamped(_ width: CGFloat) -> CGFloat {
        min(max(width, sidebarWidthRange.lowerBound), sidebarWidthRange.upperBound)
    }
}
