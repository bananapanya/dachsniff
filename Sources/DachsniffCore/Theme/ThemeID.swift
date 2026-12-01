import Foundation

/// 앱의 색 테마. 기본(`system`)은 시스템 색을 그대로 쓰고 팔레트가 없다.
public enum ThemeID: String, CaseIterable, Codable {
    case system
    /// 닥스: 크림·캐러멜(라이트), 짙은 갈색·에스프레소(다크). 앱 이름의 닥스훈트 색.
    case dachs
    /// 흑연: 중립 회색과 차분한 강철색 강조.
    case graphite
    /// 숲: 세이지·이끼 녹색.
    case forest
    /// 서리: 차가운 청회색과 서리 낀 파란 강조.
    case frost
    case vintage
    case iris
    case glass

    public var title: String {
        switch self {
        case .system: return "기본"
        case .dachs: return "닥스"
        case .graphite: return "흑연"
        case .forest: return "숲"
        case .frost: return "서리"
        case .vintage: return "빈티지 레트로"
        case .iris: return "아이리스"
        case .glass: return "글라스"
        }
    }

    /// 이 테마의 색. 기본 테마는 nil(시스템 색을 쓴다).
    public var palette: ThemePalette? {
        switch self {
        case .system: return nil
        case .dachs: return .dachs
        case .graphite: return .graphite
        case .forest: return .forest
        case .frost: return .frost
        case .vintage: return .vintage
        case .iris: return .iris
        case .glass: return .glass
        }
    }
}
