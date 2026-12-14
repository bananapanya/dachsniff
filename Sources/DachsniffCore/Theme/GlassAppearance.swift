/// 선택한 테마와 별개로 유지하는 유리 재질 설정. 두 값 모두 백분율이다.
public struct GlassAppearance: Equatable {
    public static let standard = GlassAppearance(transparency: 60, tint: 30)

    public let transparency: Int
    public let tint: Int

    public init(transparency: Int, tint: Int) {
        self.transparency = min(100, max(0, transparency))
        self.tint = min(100, max(0, tint))
    }

    /// 시스템 재질 위를 덮는 바탕색과 강조색의 불투명도.
    /// 색을 가장 진하게 해도 글자와 기호를 읽을 수 있도록 강조색의 양은 제한한다.
    public var backgroundOpacity: Double { Double(100 - transparency) / 100 }

    public func tintOpacity(isDark: Bool) -> Double {
        Double(tint) / 100 * (isDark ? 0.24 : 0.16)
    }
}
