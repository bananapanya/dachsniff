import AppKit

/// 탭을 칸의 내용 영역에 끌고 있을 때 놓을 자리(가장자리 절반 또는 전체)를 덮는 반투명 표시.
///
/// 마우스를 받지 않는다(아래 목록이 그대로 동작한다). 나타나고 사라질 때는 흐려지고, 자리가 바뀌면 미끄러진다.
final class PaneDropOverlayView: NSView {
    /// 표시 색. 테마의 강조색을 따른다(그릴 때마다 읽으므로 테마를 바꿔도 맞는다).
    static var tintColor: NSColor { Theme.accent }

    private static let animationDuration: TimeInterval = 0.15
    private static let inset: CGFloat = 4
    private static let cornerRadius: CGFloat = 6

    /// 지금 보이게 하려는 중인지. 흐려지는 애니메이션이 끝났을 때 다시 보이게 했으면 숨기지 않는다.
    private(set) var isShowing = false
    /// 마지막으로 덮으라고 한 사각형(부모 좌표). 미끄러지는 동안 `frame`은 아직 옛 값이다.
    private(set) var targetRect = NSRect.zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isHidden = true
        alphaValue = 0
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// `rect`(부모 좌표)를 덮는다. 이미 보이면 그 자리로 미끄러지고, 아니면 그 자리에서 흐리게 나타난다.
    func show(_ rect: NSRect) {
        if isShowing, !isHidden {
            guard targetRect != rect else { return }
            targetRect = rect
            animateFrame(to: rect, duration: Self.animationDuration)
            return
        }
        isShowing = true
        targetRect = rect
        // 길이 0의 애니메이션으로 옮겨, 사라지던 중에 남은 미끄러짐이 있어도 덮어 멈춘다.
        animateFrame(to: rect, duration: 0)
        isHidden = false
        needsDisplay = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.animationDuration
            animator().alphaValue = 1
        }
    }

    private func animateFrame(to rect: NSRect, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().frame = rect
        }
        needsDisplay = true
    }

    func hide() {
        guard isShowing else { return }
        isShowing = false
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.animationDuration
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, !self.isShowing else { return }
            self.isHidden = true
        })
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        guard rect.width > 0, rect.height > 0 else { return }
        let path = NSBezierPath(roundedRect: rect, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius)
        Self.tintColor.withAlphaComponent(0.18).setFill()
        path.fill()
        Self.tintColor.withAlphaComponent(0.75).setStroke()
        path.lineWidth = 2
        path.stroke()
    }
}
