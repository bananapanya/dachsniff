import AppKit
import FinderPlusCore

/// 아이콘 보기 칸의 장식: 이름 첫 줄 앞의 태그 점, 뒤의 iCloud 상태(Finder의 아이콘 보기와 같은 자리).
/// 칸 뷰(`FileIconItemView`)가 이름 줄을 나눌 때 `leadingWidth`·`trailingWidth`만큼 폭을 비워 두고, 배치할 때 위치를 넘긴다.
final class IconDecorationViews {
    private let dots = TagDotsView()
    private let badge = CloudStatusBadgeView()
    private static let gap: CGFloat = 3
    private static let badgeSide: CGFloat = 14

    var dotDiameter: CGFloat {
        get { dots.dotDiameter }
        set { if dots.dotDiameter != newValue { dots.dotDiameter = newValue } }
    }

    var backgroundStyle: NSView.BackgroundStyle = .normal {
        didSet {
            dots.backgroundStyle = backgroundStyle
            badge.backgroundStyle = backgroundStyle
        }
    }

    func install(in view: NSView) {
        for subview in [dots, badge] as [NSView] {
            subview.isHidden = true
            view.addSubview(subview)
        }
    }

    func apply(_ decoration: ItemDecoration?) {
        let decoration = decoration ?? .empty
        dots.tags = decoration.tags
        badge.info = decoration.cloud
    }

    private var hasDots: Bool { dots.intrinsicContentSize.width > 0 }

    /// 이름 첫 줄 앞에 비울 폭.
    var leadingWidth: CGFloat { hasDots ? ceil(dots.intrinsicContentSize.width) + Self.gap : 0 }
    /// 이름 첫 줄 뒤에 비울 폭.
    var trailingWidth: CGFloat { badge.hasBadge ? Self.badgeSide + Self.gap : 0 }

    /// - Parameters:
    ///   - lineX: 첫 줄(장식 포함)이 시작하는 x.
    ///   - lineTop, lineHeight: 첫 줄의 위치와 높이(칸 좌표, 위가 0).
    ///   - textWidth: 첫 줄 글자 폭.
    func layout(lineX: CGFloat, lineTop: CGFloat, lineHeight: CGFloat, textWidth: CGFloat) {
        let size = dots.intrinsicContentSize
        dots.isHidden = !hasDots
        dots.frame = NSRect(x: lineX, y: (lineTop + (lineHeight - size.height) / 2).rounded(), width: size.width, height: size.height)
        badge.isHidden = !badge.hasBadge
        let badgeX = lineX + leadingWidth + textWidth + Self.gap
        badge.frame = NSRect(x: badgeX.rounded(), y: (lineTop + (lineHeight - Self.badgeSide) / 2).rounded(),
                             width: Self.badgeSide, height: Self.badgeSide)
    }

    /// 이름을 그리지 않는 칸(갤러리의 필름 띠)에서는 숨긴다.
    func hide() {
        dots.isHidden = true
        badge.isHidden = true
    }

    /// 확인용(스냅샷): "점 red,blue · 구름 notDownloaded" 꼴.
    var summary: String {
        var parts: [String] = []
        if hasDots { parts.append("점 " + TagCatalog.dotColors(for: dots.tags).map { "\($0)" }.joined(separator: ",")) }
        if badge.hasBadge { parts.append("구름 \(badge.info.state)") }
        return parts.joined(separator: " · ")
    }
}
