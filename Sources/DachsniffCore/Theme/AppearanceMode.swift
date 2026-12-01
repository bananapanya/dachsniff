import Foundation

/// 앱의 외관(밝기). 시스템은 macOS 설정을 따른다.
public enum AppearanceMode: String, CaseIterable, Codable {
    case system
    case light
    case dark

    public var title: String {
        switch self {
        case .system: return "시스템"
        case .light: return "라이트"
        case .dark: return "다크"
        }
    }
}
