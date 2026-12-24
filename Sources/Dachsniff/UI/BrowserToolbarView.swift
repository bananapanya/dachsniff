import AppKit

/// 이동·경로·보기·작업을 같은 높이로 묶고, 경로에 남은 너비를 모두 준다.
/// 분할한 칸에서는 터미널 → 공유 → 미리보기 순으로 접고 보기 방식을 메뉴 단추로 바꾼다.
/// 더 좁아지면 보기 메뉴와 이동 단추도 하나씩 접는다. 검색과 경로 입력은 남긴다.
final class BrowserToolbarView: NSView {
    static let height: CGFloat = 44
    private static let groupHeight: CGFloat = 30
    private static let padding: CGFloat = 2
    private static let minimumPathWidth: CGFloat = 160
    private static let compactPathWidth: CGFloat = 76

    private let navigationSurface = ChromeSurface(style: .group)
    private let modeSurface = ChromeSurface(style: .group)
    private let actionSurface = ChromeSurface(style: .group)

    private let leading: [NSView]
    private let pathBar: NSView
    private let modeSwitcher: NSView
    private let modeMenuButton: NSView
    /// 접는 순서대로(먼저 숨길 것이 앞).
    private let collapsible: [NSView]
    /// 맨 오른쪽에 늘 보이는 단추(접지 않는다).
    private let pinned: [NSView]

    private(set) var isModeCollapsed = false

    init(leading: [NSView], pathBar: NSView, modeSwitcher: NSView, modeMenuButton: NSView, collapsible: [NSView], pinned: [NSView]) {
        self.leading = leading
        self.pathBar = pathBar
        self.modeSwitcher = modeSwitcher
        self.modeMenuButton = modeMenuButton
        self.collapsible = collapsible
        self.pinned = pinned
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: Self.height))
        for surface in [navigationSurface, modeSurface, actionSurface] { addSubview(surface) }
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
        let compact = bounds.width < 400
        let inset: CGFloat = compact ? 7 : 10
        let gap: CGFloat = compact ? 5 : 8

        var navigation = leading
        var modes = [modeSwitcher]
        var actions = Array(collapsible.reversed()) + pinned
        var pathWidth = bounds.width - 2 * inset - 3 * gap
            - groupWidth(navigation) - groupWidth(modes) - groupWidth(actions)

        for button in collapsible {
            button.isHidden = pathWidth < Self.minimumPathWidth
            if button.isHidden {
                actions.removeAll { $0 === button }
                pathWidth += button.intrinsicContentSize.width
            }
        }
        isModeCollapsed = pathWidth < Self.minimumPathWidth
        if isModeCollapsed {
            modes = [modeMenuButton]
            pathWidth += modeSwitcher.intrinsicContentSize.width - modeMenuButton.intrinsicContentSize.width
        }
        if pathWidth < Self.compactPathWidth {
            pathWidth += groupWidth(modes) + gap
            modes = []
        }
        modeSwitcher.isHidden = isModeCollapsed
        modeMenuButton.isHidden = !isModeCollapsed || modes.isEmpty
        for button in leading.reversed() {
            button.isHidden = pathWidth < Self.compactPathWidth
            if button.isHidden {
                navigation.removeLast()
                pathWidth += button.intrinsicContentSize.width
                if navigation.isEmpty { pathWidth += 2 * Self.padding + gap }
            }
        }

        let right = bounds.width - inset
        let actionX = right - groupWidth(actions)
        place(actions, on: actionSurface, x: actionX)
        place(modes, on: modeSurface, x: actionX - gap - groupWidth(modes))
        place(navigation, on: navigationSurface, x: inset)

        let pathX = navigation.isEmpty ? inset : navigationSurface.frame.maxX + gap
        // 창보다 작은 분할 칸에서도 입력 필드의 내부 여백 제약을 지킨다.
        pathBar.isHidden = pathWidth < 24
        pathBar.frame = frame(x: pathX, width: max(24, pathWidth))
    }

    private func groupWidth(_ controls: [NSView]) -> CGFloat {
        guard !controls.isEmpty else { return 0 }
        return controls.reduce(Self.padding * 2) { $0 + $1.intrinsicContentSize.width }
    }

    private func frame(x: CGFloat, width: CGFloat) -> NSRect {
        NSRect(x: x, y: ((bounds.height - Self.groupHeight) / 2).rounded(), width: width, height: Self.groupHeight)
    }

    private func place(_ controls: [NSView], on surface: ChromeSurface, x: CGFloat) {
        surface.isHidden = controls.isEmpty
        guard !controls.isEmpty else { return }
        surface.frame = frame(x: x, width: groupWidth(controls))
        var left = x + Self.padding
        for control in controls {
            let size = control.intrinsicContentSize
            control.frame = NSRect(x: left, y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height)
            left += size.width
        }
    }
}
