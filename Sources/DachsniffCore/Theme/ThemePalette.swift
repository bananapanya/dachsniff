import Foundation

/// 테마 색의 역할. UI는 역할로만 색을 묻는다.
public enum ThemeRole: String, CaseIterable {
    /// 탭 막대 바탕(선택되지 않은 탭 뒤).
    case chrome
    /// 탭 막대 하단과 도구 막대, 상태 줄, 칸 바탕.
    case surface
    /// 목록·아이콘·컬럼·갤러리의 바탕.
    case content
    /// 사이드바 바탕.
    case sidebar
    /// 활성 탭 표시, 놓기 표시, 선택 강조. 선택된 행의 흰 글자가 읽혀야 한다.
    case accent
    /// 구분선. 불투명하다(겹쳐 그려도 같은 색).
    case separator
    /// 경로 바 같은 입력란 바탕.
    case field
}

/// 테마 하나의 색 전부. 역할마다 라이트·다크 색이 있다.
public struct ThemePalette: Equatable {
    public var chrome: ThemeColorPair
    public var surface: ThemeColorPair
    public var content: ThemeColorPair
    public var sidebar: ThemeColorPair
    public var accent: ThemeColorPair
    public var separator: ThemeColorPair
    public var field: ThemeColorPair

    /// 소형 기호는 선택 행 바탕보다 밝아야 어두운 막대 위에서도 읽힌다.
    public var indicator: ThemeColorPair {
        let dark = accent.dark
        func lift(_ value: Double) -> Double { value + (1 - value) * 0.43 }
        return ThemeColorPair(
            light: accent.light,
            dark: RGBAColor(red: lift(dark.red), green: lift(dark.green), blue: lift(dark.blue)))
    }

    public init(
        chrome: ThemeColorPair, surface: ThemeColorPair, content: ThemeColorPair, sidebar: ThemeColorPair,
        accent: ThemeColorPair, separator: ThemeColorPair, field: ThemeColorPair
    ) {
        self.chrome = chrome
        self.surface = surface
        self.content = content
        self.sidebar = sidebar
        self.accent = accent
        self.separator = separator
        self.field = field
    }

    public subscript(role: ThemeRole) -> ThemeColorPair {
        switch role {
        case .chrome: return chrome
        case .surface: return surface
        case .content: return content
        case .sidebar: return sidebar
        case .accent: return accent
        case .separator: return separator
        case .field: return field
        }
    }
}
