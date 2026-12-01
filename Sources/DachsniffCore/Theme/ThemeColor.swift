import Foundation

/// sRGB 색 하나(0...1). UI가 `NSColor`로 바꿔 쓴다.
public struct RGBAColor: Equatable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `0xRRGGBB` 형식.
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            alpha: alpha)
    }

    public static let white = RGBAColor(red: 1, green: 1, blue: 1)
    public static let black = RGBAColor(red: 0, green: 0, blue: 0)

    /// WCAG 상대 휘도(알파는 무시한다).
    public var relativeLuminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 대비(1...21). 글자가 읽히는지 테스트에서 확인하는 데 쓴다.
    public func contrastRatio(with other: RGBAColor) -> Double {
        let lighter = max(relativeLuminance, other.relativeLuminance)
        let darker = min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

/// 한 역할의 라이트·다크 색.
public struct ThemeColorPair: Equatable {
    public var light: RGBAColor
    public var dark: RGBAColor

    public init(light: RGBAColor, dark: RGBAColor) {
        self.light = light
        self.dark = dark
    }

    public init(light: UInt32, dark: UInt32) {
        self.init(light: RGBAColor(hex: light), dark: RGBAColor(hex: dark))
    }

    public func color(isDark: Bool) -> RGBAColor {
        isDark ? dark : light
    }
}
