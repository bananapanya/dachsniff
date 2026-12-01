import Foundation

/// 테마 색의 역할. UI는 역할로만 색을 묻는다.
public enum ThemeRole: String, CaseIterable {
    /// 탭 막대 바탕(선택되지 않은 탭 뒤).
    case chrome
    /// 선택된 탭, 위쪽 줄, 상태 줄, 칸 바탕. 선택된 탭이 위쪽 줄과 이어 보이도록 같은 색이다.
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
