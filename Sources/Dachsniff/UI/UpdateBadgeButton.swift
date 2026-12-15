import AppKit

/// 오른쪽 위 탭 막대에 한 번만 표시한다. 폭이 좁아져도 도움말(툴팁)과 VoiceOver에는 상태와 버전을 남긴다.
final class UpdateBadgeButton: ToolbarButton {
    private let text: NSAttributedString
    private let textSize: NSSize

    let badge: UpdateBadge

    init(_ badge: UpdateBadge) {
        self.badge = badge
        text = NSAttributedString(string: badge.title, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white,
        ])
        textSize = text.size()
        super.init(symbol: badge.symbol, label: badge.help, pointSize: 13, weight: .medium,
                   size: NSSize(width: 26, height: 24))
        shape = .rounded(12)
        showsAccentBackground = true
        // 툴팁은 버전과 동작을 알리고, VoiceOver에는 접혀도 지금 상태를 먼저 읽어 준다.
        setAccessibilityLabel(badge.title)
        setAccessibilityHelp(badge.help)
        target = NSApp.delegate
        action = #selector(AppDelegate.showUpdateStatus(_:))
    }

    /// 탭과 + 단추를 먼저 확보하고 버전 문구, 기호 순으로 접는다.
    func place(right: CGFloat, available: CGFloat, tabs: CGFloat) -> CGFloat {
        let fullWidth = ceil(textSize.width) + 38
        let expanded = available >= tabs * 76 + fullWidth + 4
        isHidden = available < tabs * 22 + 30
        guard !isHidden else { return 0 }
        let width = expanded ? fullWidth : 26
        frame = NSRect(x: right - width, y: TabItemView.contentCenterY - 12, width: width, height: 24)
        let offset = expanded ? 15 - width / 2 : 0
        if imageOffset != offset { imageOffset = offset }
        return width + 4
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if imageOffset != 0 {
            text.draw(at: NSPoint(x: 27, y: ((bounds.height - textSize.height) / 2).rounded()))
        }
    }
}
