import AppKit
import DachsniffCore

/// 지금 테마의 색. 모두 동적 색이라 한 번 받아 두어도 라이트·다크와 테마 변경을 따라간다.
///
/// 레이어에 `cgColor`로 넘긴 색은 그때 값으로 굳는다. 그런 뷰는 `updateLayer`(또는 `draw`)에서 다시 넘긴다.
enum Theme {
    /// 탭 막대 바탕.
    static var chrome: NSColor { ThemeManager.shared.color(.chrome) }
    /// 선택된 탭, 위쪽 줄, 상태 줄, 칸 바탕.
    static var surface: NSColor { ThemeManager.shared.color(.surface) }
    /// 목록·아이콘·컬럼·갤러리 바탕.
    static var content: NSColor { ThemeManager.shared.color(.content) }
    /// 사이드바 바탕. 기본 테마에서는 쓰지 않고 시스템 반투명 바탕을 둔다.
    static var sidebar: NSColor { ThemeManager.shared.color(.sidebar) }
    /// 활성 탭, 놓기 표시, 선택 강조. 탭 끌어 놓기의 놓을 자리 표시도 이 색을 쓴다.
    static var accent: NSColor { ThemeManager.shared.color(.accent) }
    /// 구분선.
    static var separator: NSColor { ThemeManager.shared.color(.separator) }
    /// 경로 바 같은 입력란 바탕.
    static var field: NSColor { ThemeManager.shared.color(.field) }

    /// 탭 막대와 설정 견본은 같은 마감을 쓴다. 좌표의 위쪽이 minY다.
    static func drawChrome(in rect: NSRect, theme: ThemeID, color: (ThemeRole) -> NSColor) {
        color(.chrome).setFill()
        rect.fill()
        switch theme {
        case .vintage:
            let line = max(1, rect.height / 18)
            for (offset, ink) in [color(.accent), color(.separator)].enumerated() {
                ink.withAlphaComponent(0.55).setFill()
                NSRect(x: rect.minX, y: rect.maxY - CGFloat(4 - 2 * offset) * line,
                       width: rect.width, height: line).fill(using: .sourceOver)
            }
        case .glass:
            NSGradient(colors: [color(.sidebar), color(.surface), color(.chrome)])?.draw(in: rect, angle: 8)
        default: break
        }
    }

    // MARK: - 파생 색

    /// 목록 줄무늬의 두 번째 줄(테마일 때만 쓴다. 기본 테마는 시스템이 그린다).
    static let stripe = dynamic("theme.stripe") { isDark, palette in
        guard let palette else { return .controlBackgroundColor }
        let content = NSColor(palette.content.color(isDark: isDark))
        return content.blended(withFraction: isDark ? 0.035 : 0.03, of: isDark ? .white : .black) ?? content
    }

    /// 포커스가 있는 선택(흰 글자가 올라간다).
    static let selection = dynamic("theme.selection") { isDark, palette in
        palette.map { NSColor($0.accent.color(isDark: isDark)) } ?? .selectedContentBackgroundColor
    }

    /// 포커스가 없는 선택(보통 글자가 올라간다). 테마에서는 바탕에 강조색을 옅게 섞는다.
    static let unemphasizedSelection = dynamic("theme.unemphasizedSelection") { isDark, palette in
        guard let palette else { return .unemphasizedSelectedContentBackgroundColor }
        let content = NSColor(palette.content.color(isDark: isDark))
        return content.blended(withFraction: isDark ? 0.32 : 0.2, of: NSColor(palette.accent.color(isDark: isDark))) ?? content
    }

    /// 마우스를 올린 단추·탭의 옅은 바탕.
    static let hover = dynamic("theme.hover") { isDark, _ in
        (isDark ? NSColor.white : NSColor.black).withAlphaComponent(isDark ? 0.08 : 0.06)
    }

    /// 누르고 있는 단추의 바탕.
    static let pressed = dynamic("theme.pressed") { isDark, _ in
        (isDark ? NSColor.white : NSColor.black).withAlphaComponent(isDark ? 0.14 : 0.11)
    }

    /// 보기 방식 단추 무리의 바탕 홈.
    static let track = dynamic("theme.track") { isDark, _ in
        (isDark ? NSColor.white : NSColor.black).withAlphaComponent(isDark ? 0.06 : 0.05)
    }

    /// 홈 안에서 고른 칸(떠 있는 조각). 라이트는 입력란 색, 다크는 바탕보다 밝게.
    static let raised = dynamic("theme.raised") { isDark, palette in
        if isDark { return NSColor.white.withAlphaComponent(0.13) }
        return palette.map { NSColor($0.field.light) } ?? .white
    }

    // MARK: - 동적 색 만들기

    /// `provider`는 (다크인지, 지금 팔레트)로 색을 돌려준다. 시스템 색은 그 외관으로 풀어 고정한 값을 쓴다.
    static func dynamic(_ name: String, _ provider: @escaping (_ isDark: Bool, _ palette: ThemePalette?) -> NSColor) -> NSColor {
        NSColor(name: NSColor.Name(name)) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            var resolved = NSColor.clear
            appearance.performAsCurrentDrawingAppearance {
                let color = provider(isDark, ThemeManager.shared.palette)
                resolved = color.usingColorSpace(.sRGB) ?? color
            }
            return resolved
        }
    }
}
