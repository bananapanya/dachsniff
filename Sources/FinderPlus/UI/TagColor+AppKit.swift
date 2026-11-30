import AppKit
import FinderPlusCore

extension TagColor {
    /// 화면에 그릴 색. 색 없는 태그는 nil. 시스템 색이라 밝은·어두운 외관에 따라 바뀐다.
    var nsColor: NSColor? {
        switch self {
        case .none: return nil
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        }
    }

    /// 메뉴·목록에 쓰는 동그라미 이미지. 색 없는 태그는 회색 테두리만 그린다.
    func dotImage(diameter: CGFloat = 12) -> NSImage {
        let size = NSSize(width: diameter, height: diameter)
        let image = NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 0.75, dy: 0.75)
            let path = NSBezierPath(ovalIn: inset)
            if let fill = nsColor {
                fill.setFill()
                path.fill()
                fill.shadow(withLevel: 0.2)?.setStroke()
            } else {
                NSColor.secondaryLabelColor.setStroke()
            }
            path.lineWidth = 1
            path.stroke()
            return true
        }
        image.accessibilityDescription = standardName ?? "색 없음"
        return image
    }
}
