import AppKit
import FinderPlusCore

/// 분할 트리의 분할 노드 하나(`PaneSplit`)를 그리는 컨테이너.
///
/// 자식 크기는 모델의 비율로만 정한다. 창 크기가 바뀌어도 비율이 유지된다.
/// 구분선을 끌면 새 비율을 `onUserResize`로 알리고, 모델이 고친 값을 `setFractions`로 다시 받는다.
///
/// `NSSplitView`를 쓰지 않는 이유: 자동 레이아웃과 섞이면 프로그램으로 정한 위치를 되돌리고,
/// 사용자가 끈 것과 그 밖의 크기 변경을 알림으로 구분할 수 없어 모델과 어긋난다.
final class PaneSplitView: NSView {
    /// 칸 하나의 최소 크기(포인트). 경로 바와 버튼이 들어갈 만큼.
    static let minimumPaneWidth: CGFloat = 220
    static let minimumPaneHeight: CGFloat = 140
    static let dividerThickness: CGFloat = 1
    /// 1포인트 구분선을 잡기 쉽도록 양옆으로 넓힌 끌기 영역.
    private static let dividerGrabMargin: CGFloat = 3

    let splitID: UUID
    let axis: SplitAxis
    /// 사용자가 구분선을 끌어 비율이 바뀌었을 때.
    var onUserResize: (([Double]) -> Void)?

    private(set) var fractions: [Double] = []
    private(set) var paneViews: [NSView] = []
    /// 끌고 있는 구분선 번호와, 누른 점과 구분선 사이의 거리.
    private var drag: (index: Int, grabOffset: CGFloat)?

    init(splitID: UUID, axis: SplitAxis) {
        self.splitID = splitID
        self.axis = axis
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        setAccessibilityRole(.splitGroup)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    private var isSideBySide: Bool { axis == .sideBySide }

    // MARK: - 외부 인터페이스

    /// 자식 뷰를 순서대로 맞춘다. 이미 같으면 건드리지 않는다(포커스와 스크롤 위치를 지키기 위해).
    func setPaneViews(_ views: [NSView]) {
        let unchanged = paneViews.map(ObjectIdentifier.init) == views.map(ObjectIdentifier.init)
        guard !unchanged || views.contains(where: { $0.superview !== self }) else { return }
        for view in paneViews where !views.contains(where: { $0 === view }) && view.superview === self {
            view.removeFromSuperview()
        }
        for view in views where view.superview !== self {
            view.removeFromSuperview()
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = []
            addSubview(view)
        }
        paneViews = views
        layoutPanes()
    }

    /// 모델의 비율을 반영한다. 지금 배치와 사실상 같으면 다시 배치하지 않는다(끌기 중 되먹임을 막는다).
    func setFractions(_ newFractions: [Double]) {
        let unchanged = PaneGeometry.sameFractions(newFractions, fractions)
        fractions = newFractions
        if !unchanged {
            layoutPanes()
        }
    }

    /// 구분선을 옮긴다. `position`은 구분선 앞쪽 가장자리의 좌표(이 뷰 기준)다.
    /// 마우스로 끌 때 쓰는 경로이며, 양옆 칸이 최소 크기보다 작아지지 않게 맞춘다.
    func moveDivider(_ index: Int, to position: CGFloat) {
        guard paneViews.indices.contains(index + 1) else { return }
        var lengths = paneViews.map(length(of:))
        let start = origin(of: paneViews[index])
        let end = origin(of: paneViews[index + 1]) + lengths[index + 1]
        let thickness = Self.dividerThickness
        let lower = start + minimumLength
        let upper = end - thickness - minimumLength
        let clamped = lower <= upper ? min(max(position, lower), upper) : (start + end - thickness) / 2

        lengths[index] = clamped - start
        lengths[index + 1] = end - thickness - clamped
        fractions = PaneGeometry.fractions(lengths: lengths.map(Double.init))
        layoutPanes()
        onUserResize?(fractions)
    }

    // MARK: - 배치

    override var isFlipped: Bool { true }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        layoutPanes()
    }

    /// 비율대로 자식의 프레임을 정한다. 경계를 정수 포인트에 맞춘다.
    private func layoutPanes() {
        guard !paneViews.isEmpty else { return }
        let ratios = fractions.count == paneViews.count
            ? fractions
            : PaneGeometry.fractions(lengths: paneViews.map { _ in 1 })
        let axisLength = isSideBySide ? bounds.width : bounds.height
        let available = Double(max(axisLength - Self.dividerThickness * CGFloat(paneViews.count - 1), 0))
        let lengths = PaneGeometry.lengths(fractions: ratios, available: available)

        var offset: CGFloat = 0
        for (view, length) in zip(paneViews, lengths) {
            let length = CGFloat(length)
            view.frame = isSideBySide
                ? NSRect(x: offset, y: 0, width: length, height: bounds.height)
                : NSRect(x: 0, y: offset, width: bounds.width, height: length)
            offset += length + Self.dividerThickness
        }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    private func origin(of view: NSView) -> CGFloat {
        isSideBySide ? view.frame.minX : view.frame.minY
    }

    private func length(of view: NSView) -> CGFloat {
        isSideBySide ? view.frame.width : view.frame.height
    }

    private var minimumLength: CGFloat {
        isSideBySide ? Self.minimumPaneWidth : Self.minimumPaneHeight
    }

    // MARK: - 구분선

    /// 구분선 `index`(자식 `index`와 `index + 1` 사이)의 영역. `margin`만큼 양옆으로 넓힌다.
    private func dividerRect(_ index: Int, margin: CGFloat = 0) -> NSRect {
        let position = origin(of: paneViews[index]) + length(of: paneViews[index])
        return isSideBySide
            ? NSRect(x: position - margin, y: 0, width: Self.dividerThickness + margin * 2, height: bounds.height)
            : NSRect(x: 0, y: position - margin, width: bounds.width, height: Self.dividerThickness + margin * 2)
    }

    private func dividerIndex(at point: NSPoint) -> Int? {
        guard paneViews.count > 1 else { return nil }
        return (0..<(paneViews.count - 1)).first { dividerRect($0, margin: Self.dividerGrabMargin).contains(point) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        for index in 0..<max(paneViews.count - 1, 0) {
            dividerRect(index).fill()
        }
    }

    /// 구분선 근처의 클릭은 칸보다 먼저 받는다.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, !isHidden else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        if bounds.contains(local), dividerIndex(at: local) != nil {
            return self
        }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        let cursor: NSCursor = isSideBySide ? .resizeLeftRight : .resizeUpDown
        for index in 0..<max(paneViews.count - 1, 0) {
            addCursorRect(dividerRect(index, margin: Self.dividerGrabMargin), cursor: cursor)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = dividerIndex(at: point) else { return }
        let divider = dividerRect(index)
        drag = (index, (isSideBySide ? point.x - divider.minX : point.y - divider.minY))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let point = convert(event.locationInWindow, from: nil)
        moveDivider(drag.index, to: (isSideBySide ? point.x : point.y) - drag.grabOffset)
    }

    override func mouseUp(with event: NSEvent) {
        drag = nil
    }
}
