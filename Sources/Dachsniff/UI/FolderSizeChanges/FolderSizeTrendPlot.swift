import AppKit
import DachsniffCore

/// 추이의 선 그래프. 색은 그릴 때마다 테마에서 읽는다.
final class FolderSizeTrendPlot: NSView {
    /// 마우스가 가리키는 기록이 바뀌었을 때.
    var onHover: (() -> Void)?
    /// 기록을 눌렀을 때.
    var onPick: ((FolderSizeTrend.Point) -> Void)?
    /// 마우스에서 가장 가까운 기록. 그래프 밖이면 nil.
    private(set) var hovered: FolderSizeTrend.Point?

    private var points: [FolderSizeTrend.Point] = []
    private var comparedDay: CalendarDay?
    private var sizeAxis = FolderSizeAxis(sizes: [])
    private var themeObservation: NotificationObservation?

    private static let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    /// 날짜 글자 하나에 드는 너비. "2026년 1월"도 이웃과 떨어진다.
    private static let dayLabelWidth: CGFloat = 76
    private static let dotRadius: CGFloat = 4

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        themeObservation = NotificationObservation(name: ThemeManager.didChangeNotification, object: nil) { [weak self] in
            self?.needsDisplay = true
        }
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    func show(_ trend: FolderSizeTrend, comparedDay: CalendarDay?) {
        points = trend.points
        self.comparedDay = comparedDay
        sizeAxis = FolderSizeAxis(sizes: points.map(\.size))
        hovered = nil
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    // MARK: - 자리

    /// 선이 그려지는 곳. 왼쪽에 크기, 아래에 날짜를 적을 자리를 둔다.
    private var area: NSRect {
        let labels = sizeAxis.ticks.map { Self.text(sizeAxis.label($0)).size().width }.max() ?? 0
        let left = labels.rounded(.up) + 8
        return NSRect(x: left, y: 6, width: max(1, bounds.width - left - Self.dotRadius - 2), height: max(1, bounds.height - 6 - 20))
    }

    private func dayAxis(in area: NSRect) -> FolderSizeDayAxis? {
        guard let first = points.first, let last = points.last else { return nil }
        return FolderSizeDayAxis(from: first.day, to: last.day, limit: max(2, Int(area.width / Self.dayLabelWidth)))
    }

    private func location(of point: FolderSizeTrend.Point, on days: FolderSizeDayAxis, in area: NSRect) -> NSPoint {
        NSPoint(x: area.minX + area.width * days.position(of: point.day), y: height(of: point.size, in: area))
    }

    private func height(of size: Int64, in area: NSRect) -> CGFloat {
        area.maxY - area.height * sizeAxis.position(of: size)
    }

    // MARK: - 마우스

    override func mouseEntered(with event: NSEvent) {
        hover(at: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseMoved(with event: NSEvent) {
        hover(at: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseExited(with event: NSEvent) {
        hover(at: nil)
    }

    override func mouseDown(with event: NSEvent) {
        hover(at: convert(event.locationInWindow, from: nil).x)
        if let hovered { onPick?(hovered) }
    }

    override func resetCursorRects() {
        if onPick != nil, !points.isEmpty { addCursorRect(area, cursor: .pointingHand) }
    }

    /// 선을 정확히 짚지 않아도 되게 가로 자리만 본다.
    func hover(at x: CGFloat?) {
        let area = self.area
        var nearest: FolderSizeTrend.Point?
        if let x, let days = dayAxis(in: area) {
            nearest = points.min { abs(location(of: $0, on: days, in: area).x - x) < abs(location(of: $1, on: days, in: area).x - x) }
        }
        guard nearest != hovered else { return }
        hovered = nearest
        needsDisplay = true
        onHover?()
    }

    // MARK: - 그리기

    override func draw(_ dirtyRect: NSRect) {
        let area = self.area
        guard let days = dayAxis(in: area), let last = points.last else { return }
        drawGrid(days, in: area)
        drawLine(points.map { location(of: $0, on: days, in: area) }, in: area)
        if let comparedDay, comparedDay >= days.first {
            drawVertical(at: area.minX + area.width * days.position(of: comparedDay), in: area, dashed: true)
        }
        if let compared = comparedDay.flatMap({ day in points.first { $0.day == day } }) {
            drawDot(at: location(of: compared, on: days, in: area), isHollow: true)
        }
        drawDot(at: location(of: last, on: days, in: area))
        if let hovered {
            let location = location(of: hovered, on: days, in: area)
            drawVertical(at: location.x, in: area, dashed: false)
            drawDot(at: location)
        }
    }

    private func drawGrid(_ days: FolderSizeDayAxis, in area: NSRect) {
        for tick in sizeAxis.ticks {
            let y = height(of: tick, in: area).rounded()
            // 글자를 그리면 칠하는 색이 글자색으로 바뀌므로 줄마다 다시 정한다.
            Theme.separator.setFill()
            NSRect(x: area.minX, y: y, width: area.width, height: 1).fill()
            let text = Self.text(sizeAxis.label(tick)), size = text.size()
            text.draw(at: NSPoint(x: area.minX - 8 - size.width, y: y - size.height / 2))
        }
        for day in days.ticks {
            let text = Self.text(days.label(day)), width = text.size().width
            let x = area.minX + area.width * days.position(of: day) - width / 2
            text.draw(at: NSPoint(x: min(max(x, area.minX), bounds.maxX - width), y: area.maxY + 6))
        }
    }

    private func drawLine(_ locations: [NSPoint], in area: NSRect) {
        guard let first = locations.first, let last = locations.last else { return }
        let line = NSBezierPath()
        line.move(to: first)
        locations.dropFirst().forEach(line.line(to:))
        line.lineWidth = 2
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        if let fill = line.copy() as? NSBezierPath {
            fill.line(to: NSPoint(x: last.x, y: area.maxY))
            fill.line(to: NSPoint(x: first.x, y: area.maxY))
            fill.close()
            Theme.accent.withAlphaComponent(0.12).setFill()
            fill.fill()
        }
        Theme.accent.setStroke()
        line.stroke()
    }

    private func drawVertical(at x: CGFloat, in area: NSRect, dashed: Bool) {
        let line = NSBezierPath()
        line.move(to: NSPoint(x: x.rounded() + 0.5, y: area.minY))
        line.line(to: NSPoint(x: x.rounded() + 0.5, y: area.maxY))
        if dashed { line.setLineDash([4, 3], count: 2, phase: 0) }
        NSColor.secondaryLabelColor.setStroke()
        line.stroke()
    }

    /// 선과 겹쳐도 보이게 바탕색 테를 두른다. 비교한 날은 속을 비워 지금과 구별한다.
    private func drawDot(at center: NSPoint, isHollow: Bool = false) {
        func circle(_ radius: CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        Theme.surface.setFill()
        circle(Self.dotRadius + 2).fill()
        Theme.accent.setFill()
        circle(Self.dotRadius).fill()
        if isHollow {
            Theme.surface.setFill()
            circle(Self.dotRadius - 2).fill()
        }
    }

    private static func text(_ string: String) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: labelFont, .foregroundColor: NSColor.secondaryLabelColor])
    }
}
