import Foundation

/// 전역 단축키로 부를 수 있는 동작.
public enum HotKeyAction: String, CaseIterable, Codable {
    /// Dachsniff를 앞으로 가져오고, 창이 없으면 새 창을 연다.
    case bringToFront
    /// 빠른 검색 창을 연다.
    case quickSearch

    public var title: String {
        switch self {
        case .bringToFront: return "Dachsniff 열기"
        case .quickSearch: return "빠른 검색"
        }
    }
}
