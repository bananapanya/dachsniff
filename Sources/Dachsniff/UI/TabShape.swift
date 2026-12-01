import AppKit

/// 탭의 모양 그리기. 선택된 탭은 위 모서리가 둥글고 아래 끝이 바깥으로 휘어 막대 경계선과 이어진다
/// (아래 위쪽 줄과 한 덩어리로 보인다). 마우스를 올린 탭은 둥근 사각형의 옅은 바탕이다.
enum TabShape {
    /// 선택된 탭의 위 모서리 반지름과, 아래에서 막대 경계선으로 이어지는 곡선의 반지름.
    private static let cornerRadius: CGFloat = 7
    private static let flareRadius: CGFloat = 5

    /// `bounds`는 뒤집힌 좌표(위가 0)의 탭 영역, `top`은 모양의 위쪽 끝.
    static func hoverPath(in bounds: NSRect, top: CGFloat) -> NSBezierPath {
        let rect = NSRect(x: 4, y: top + 1, width: max(bounds.width - 8, 0), height: bounds.height - top - 4)
        return NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
    }

    /// `closed`가 false면 아래 변을 뺀 테두리 선(막대 경계선 자리는 그리지 않는다).
    static func selectedPath(in bounds: NSRect, top: CGFloat, closed: Bool) -> NSBezierPath {
        let flare = flareRadius, corner = cornerRadius
        let bottom = bounds.maxY
        let left = flare, right = bounds.maxX - flare
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: bottom))
        path.curve(to: NSPoint(x: left, y: bottom - flare),
                   controlPoint1: NSPoint(x: left * 0.6, y: bottom), controlPoint2: NSPoint(x: left, y: bottom - flare * 0.4))
        path.line(to: NSPoint(x: left, y: top + corner))
        path.curve(to: NSPoint(x: left + corner, y: top),
                   controlPoint1: NSPoint(x: left, y: top + corner * 0.45), controlPoint2: NSPoint(x: left + corner * 0.45, y: top))
        path.line(to: NSPoint(x: right - corner, y: top))
        path.curve(to: NSPoint(x: right, y: top + corner),
                   controlPoint1: NSPoint(x: right - corner * 0.45, y: top), controlPoint2: NSPoint(x: right, y: top + corner * 0.45))
        path.line(to: NSPoint(x: right, y: bottom - flare))
        path.curve(to: NSPoint(x: bounds.maxX, y: bottom),
                   controlPoint1: NSPoint(x: right, y: bottom - flare * 0.4), controlPoint2: NSPoint(x: bounds.maxX - left * 0.6, y: bottom))
        if closed { path.close() }
        return path
    }

    /// 선택된 탭: 위쪽 줄과 같은 바탕(`Theme.surface`), 옅은 그림자, 안쪽 테두리, 필요하면 위쪽 강조색 띠.
    static func drawSelected(in bounds: NSRect, top: CGFloat, isDark: Bool, showsAccent: Bool) {
        let fill = selectedPath(in: bounds, top: top, closed: true)
        NSGraphicsContext.saveGraphicsState()
        // 옅은 그림자로 막대에서 살짝 떠 보이게 한다.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(isDark ? 0.45 : 0.1)
        shadow.shadowBlurRadius = 2.5
        shadow.shadowOffset = .zero
        shadow.set()
        Theme.surface.setFill()
        fill.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        // 선의 바깥쪽 절반은 잘라 안쪽 테두리만 남긴다(모양 크기가 그대로 보인다).
        fill.addClip()
        let outline = selectedPath(in: bounds, top: top, closed: false)
        outline.lineWidth = 2
        Theme.separator.setStroke()
        outline.stroke()
        if showsAccent {
            Theme.accent.setFill()
            NSRect(x: 0, y: top, width: bounds.width, height: 2.5).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
