import AppKit
import FinderPlusCore

/// 목록 행에 붙이는 iCloud 상태 표시(16×16).
///
/// - 다운로드 중: 진행률 고리(알 수 없으면 짧은 호).
/// - 다운로드 안 됨·업로드 중·오류: 해당 구름 기호. 오류는 주황색.
/// - 최신 상태: `showsCurrentState`가 true일 때만 구름을 그린다(Finder 목록처럼 기본은 비워 둔다).
/// - iCloud 항목이 아니면 아무것도 그리지 않는다.
final class CloudStatusBadgeView: NSView {
    var info: CloudSyncInfo = .notInCloud {
        didSet {
            guard info != oldValue else { return }
            updateDescription()
            needsDisplay = true
        }
    }

    var showsCurrentState = false {
        didSet { needsDisplay = true }
    }

    /// 표 셀이 선택 상태에 따라 넘겨준다. 강조된 행에서는 흰색으로 그린다.
    @objc var backgroundStyle: NSView.BackgroundStyle = .normal {
        didSet { needsDisplay = true }
    }

    static let size = NSSize(width: 16, height: 16)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var intrinsicContentSize: NSSize { Self.size }

    /// 그릴 것이 있는지. 셀에서 자리를 접을 때 쓴다.
    var hasBadge: Bool {
        switch info.state {
        case .notInCloud: return false
        case .current: return showsCurrentState
        default: return true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let side = min(bounds.width, bounds.height, Self.size.width)
        let rect = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        switch info.state {
        case .notInCloud:
            return
        case .current:
            if showsCurrentState { drawSymbol("icloud", in: rect, color: baseColor) }
        case .downloading(let percent):
            drawProgress(percent, in: rect)
        case .uploading:
            drawSymbol("icloud.and.arrow.up", in: rect, color: baseColor)
        case .notDownloaded:
            drawSymbol("icloud.and.arrow.down", in: rect, color: baseColor)
        case .error:
            drawSymbol("exclamationmark.icloud", in: rect, color: emphasized ? baseColor : .systemOrange)
        }
    }

    // MARK: - 그리기

    private var emphasized: Bool { backgroundStyle == .emphasized }
    private var baseColor: NSColor { emphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor }

    private func drawSymbol(_ name: String, in rect: NSRect, color: NSColor) {
        let configuration = NSImage.SymbolConfiguration(pointSize: rect.height * 0.72, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let size = image.size
        let target = NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        image.draw(in: target.integral)
    }

    private func drawProgress(_ percent: Double?, in rect: NSRect) {
        let ring = rect.insetBy(dx: 2, dy: 2)
        let track = NSBezierPath(ovalIn: ring)
        track.lineWidth = 1.5
        (emphasized ? baseColor.withAlphaComponent(0.4) : NSColor.tertiaryLabelColor).setStroke()
        track.stroke()

        // 위(12시)에서 시계 방향으로 채운다. 진행률을 모르면 짧은 호만 그린다.
        let fraction = percent.map { max(0.04, min(1, $0 / 100)) } ?? 0.25
        let center = NSPoint(x: ring.midX, y: ring.midY)
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: ring.width / 2, startAngle: 90,
                      endAngle: 90 - 360 * fraction, clockwise: true)
        arc.lineWidth = 2
        arc.lineCapStyle = .round
        (emphasized ? baseColor : NSColor.controlAccentColor).setStroke()
        arc.stroke()

        // 가운데 작은 아래 화살표로 "다운로드"임을 알린다.
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: center.x, y: center.y + 2.5))
        arrow.line(to: NSPoint(x: center.x, y: center.y - 2.5))
        arrow.move(to: NSPoint(x: center.x - 2, y: center.y - 0.5))
        arrow.line(to: NSPoint(x: center.x, y: center.y - 2.5))
        arrow.line(to: NSPoint(x: center.x + 2, y: center.y - 0.5))
        arrow.lineWidth = 1.2
        arrow.lineCapStyle = .round
        baseColor.setStroke()
        arrow.stroke()
    }

    private func updateDescription() {
        let text = InfoText.cloudDescription(info)
        toolTip = text
        setAccessibilityLabel(text)
    }
}
