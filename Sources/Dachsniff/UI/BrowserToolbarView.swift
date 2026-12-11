import AppKit

/// 위쪽 줄의 배치: 왼쪽 단추 무리, 늘어나는 경로 바, 오른쪽 단추 무리, 맨 오른쪽의 고정 단추(검색).
///
/// 좁은 칸에서 경로 바가 `minimumPathWidth`보다 좁아지면 오른쪽부터 접는다:
/// 터미널 → 공유를 숨기고, 그래도 좁으면 보기 방식 넷을 메뉴 단추 하나로 바꾼다.
/// 숨긴 단추의 일은 메뉴(⌥⌘T, 파일 > 공유, ⌘1–⌘4)로 할 수 있다. 고정 단추(검색)는 접지 않는다.
final class BrowserToolbarView: NSView {
    static let height: CGFloat = 38
    private static let inset: CGFloat = 8
    private static let groupSpacing: CGFloat = 8
    private static let buttonSpacing: CGFloat = 2
    private static let modeSpacing: CGFloat = 6
    private static let minimumPathWidth: CGFloat = 160

    private let leading: [NSView]
    private let pathBar: NSView
    private let modeSwitcher: NSView
    private let modeMenuButton: NSView
    /// 접는 순서대로(먼저 숨길 것이 앞).
    private let collapsible: [NSView]
    /// 맨 오른쪽에 늘 보이는 단추(접지 않는다).
    private let pinned: [NSView]

    /// 지금 보기 방식을 메뉴 단추 하나로 보이는지(확인용).
    private(set) var isModeCollapsed = false

    init(leading: [NSView], pathBar: NSView, modeSwitcher: NSView, modeMenuButton: NSView, collapsible: [NSView], pinned: [NSView] = []) {
        self.leading = leading
        self.pathBar = pathBar
        self.modeSwitcher = modeSwitcher
        self.modeMenuButton = modeMenuButton
        self.collapsible = collapsible
        self.pinned = pinned
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: Self.height))
        for view in leading + [pathBar, modeSwitcher, modeMenuButton] + collapsible + pinned {
            view.translatesAutoresizingMaskIntoConstraints = true
            addSubview(view)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("도구 막대")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.height)
    }

    override var isFlipped: Bool { true }

    // MARK: - 배치

    override func layout() {
        super.layout()
        let leadingWidth = width(of: leading)
        let fixed = Self.inset * 2 + leadingWidth + Self.groupSpacing * 2
        // 접을 단계: 0 = 모두 보임, 1 = 터미널 숨김, 2 = 공유도 숨김, 3 = 보기 방식도 메뉴 단추로.
        var stage = 0
        while stage < 3, bounds.width - fixed - trailingWidth(stage: stage) < Self.minimumPathWidth {
            stage += 1
        }
        let hiddenCount = min(stage, collapsible.count)
        let collapseMode = stage >= 3
        for (index, view) in collapsible.enumerated() {
            view.isHidden = index < hiddenCount
        }
        modeSwitcher.isHidden = collapseMode
        modeMenuButton.isHidden = !collapseMode
        isModeCollapsed = collapseMode

        var x = Self.inset
        for view in leading {
            place(view, x: x)
            x += view.intrinsicContentSize.width + Self.buttonSpacing
        }
        x += Self.groupSpacing - Self.buttonSpacing

        let trailing = trailingViews(stage: stage)
        var right = bounds.width - Self.inset
        for index in trailing.indices.reversed() {
            right -= trailing[index].intrinsicContentSize.width
            place(trailing[index], x: right)
            if index > 0 { right -= index == 1 ? Self.modeSpacing : Self.buttonSpacing }
        }
        right -= Self.groupSpacing
        let pathHeight: CGFloat = 26
        pathBar.frame = NSRect(x: x, y: ((bounds.height - pathHeight) / 2).rounded(), width: max(right - x, 0), height: pathHeight)
    }

    private func place(_ view: NSView, x: CGFloat) {
        let size = view.intrinsicContentSize
        view.frame = NSRect(x: x, y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height)
    }

    /// 오른쪽 무리(보기 방식 + 보이는 접을 단추 + 고정 단추). 보기 방식과 단추 사이는 `modeSpacing`만큼 띄운다.
    private func trailingViews(stage: Int) -> [NSView] {
        let mode = stage >= 3 ? modeMenuButton : modeSwitcher
        let shown = collapsible.enumerated().filter { $0.offset >= min(stage, collapsible.count) }.map(\.element)
        return [mode] + shown.reversed() + pinned
    }

    private func trailingWidth(stage: Int) -> CGFloat {
        let views = trailingViews(stage: stage)
        return width(of: views) + (views.count > 1 ? Self.modeSpacing - Self.buttonSpacing : 0)
    }

    private func width(of views: [NSView]) -> CGFloat {
        let widths = views.map(\.intrinsicContentSize.width)
        return widths.reduce(0, +) + Self.buttonSpacing * CGFloat(max(widths.count - 1, 0))
    }

    // MARK: - 그리기

    override func draw(_ dirtyRect: NSRect) {
        Theme.separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }
}
