import Foundation

// 테마별 색. 라이트는 바탕이 밝아 검은 글자, 다크는 바탕이 어두워 흰 글자가 읽혀야 한다(`ThemePaletteTests`가 대비를 본다).
// 탭 막대(chrome)는 위쪽 줄(surface)보다 조금 어둡게 해서 선택된 탭이 떠 보이게 한다.
// 강조색은 선택한 행의 흰 글자가 읽히도록 라이트에서는 짙게, 다크에서도 너무 밝지 않게 고른다.

extension ThemePalette {
    /// 닥스: 크림·캐러멜과 짙은 갈색·에스프레소.
    public static let dachs = ThemePalette(
        chrome: ThemeColorPair(light: 0xE8DDCC, dark: 0x1C1612),
        surface: ThemeColorPair(light: 0xF5EEE3, dark: 0x29201A),
        content: ThemeColorPair(light: 0xFFFBF5, dark: 0x211A15),
        sidebar: ThemeColorPair(light: 0xEEE4D5, dark: 0x241C17),
        accent: ThemeColorPair(light: 0xA5602A, dark: 0xBE783C),
        separator: ThemeColorPair(light: 0xD8C9B3, dark: 0x40332A),
        field: ThemeColorPair(light: 0xFFFCF7, dark: 0x1E1814))

    /// 흑연: 중립 회색과 차분한 강철색.
    public static let graphite = ThemePalette(
        chrome: ThemeColorPair(light: 0xE2E3E5, dark: 0x161719),
        surface: ThemeColorPair(light: 0xF2F3F4, dark: 0x232427),
        content: ThemeColorPair(light: 0xFCFCFD, dark: 0x1B1C1E),
        sidebar: ThemeColorPair(light: 0xEAEBED, dark: 0x1E1F22),
        accent: ThemeColorPair(light: 0x4E6B88, dark: 0x6A86A2),
        separator: ThemeColorPair(light: 0xCFD1D4, dark: 0x3A3C40),
        field: ThemeColorPair(light: 0xFFFFFF, dark: 0x1A1B1D))

    /// 숲: 세이지·이끼 녹색.
    public static let forest = ThemePalette(
        chrome: ThemeColorPair(light: 0xDCE3D6, dark: 0x131813),
        surface: ThemeColorPair(light: 0xEDF1E8, dark: 0x1E251C),
        content: ThemeColorPair(light: 0xFAFCF7, dark: 0x181E17),
        sidebar: ThemeColorPair(light: 0xE3E9DD, dark: 0x1A2119),
        accent: ThemeColorPair(light: 0x4A7A3B, dark: 0x6A9A57),
        separator: ThemeColorPair(light: 0xC8D2BF, dark: 0x344030),
        field: ThemeColorPair(light: 0xFCFDFA, dark: 0x161C15))

    /// 서리: 차가운 청회색과 서리 낀 파랑.
    public static let frost = ThemePalette(
        chrome: ThemeColorPair(light: 0xD9E2EB, dark: 0x121820),
        surface: ThemeColorPair(light: 0xEAF0F6, dark: 0x1C242E),
        content: ThemeColorPair(light: 0xF9FBFD, dark: 0x161E27),
        sidebar: ThemeColorPair(light: 0xE1E8F0, dark: 0x18212A),
        accent: ThemeColorPair(light: 0x3579B5, dark: 0x4C92CE),
        separator: ThemeColorPair(light: 0xC3CFDB, dark: 0x2F3B48),
        field: ThemeColorPair(light: 0xFDFEFF, dark: 0x141B23))
}
