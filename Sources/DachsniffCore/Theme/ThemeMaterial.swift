/// 색 테마를 바꿔도 사용자가 고른 재질은 유지한다.
public enum ThemeMaterial: String, CaseIterable {
    case automatic
    case solid
    case liquid

    public var title: String {
        switch self {
        case .automatic: return "자동"
        case .solid: return "불투명"
        case .liquid: return "리퀴드 글라스"
        }
    }

    /// 기존 설정에 재질이 없으면 글라스 테마에서만 유리 효과를 쓰던 동작을 유지한다.
    public func usesLiquid(for theme: ThemeID, reduceTransparency: Bool) -> Bool {
        guard !reduceTransparency else { return false }
        switch self {
        case .automatic: return theme == .glass
        case .solid: return false
        case .liquid: return true
        }
    }
}
