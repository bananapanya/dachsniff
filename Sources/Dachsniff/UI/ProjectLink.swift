import AppKit

/// 정보 창의 링크 줄과 도움말 메뉴가 함께 쓰는 프로젝트 주소. 순서와 이름은 Dachs 앱 공통 규격을 따른다.
enum ProjectLink {
    case website, github, issues, sponsor

    /// 정보 창 링크 줄의 순서: 웹사이트 · GitHub · 문의 · 후원하기.
    static let aboutLinks: [ProjectLink] = [.website, .github, .issues, .sponsor]

    /// README(사용 설명서). 정보 창에는 넣지 않고 도움말 메뉴 첫 항목으로만 쓴다.
    static let manual = URL(string: "https://github.com/bananapanya/dachsniff#readme")!

    var title: String {
        switch self {
        case .website: return "웹사이트"
        case .github: return "GitHub"
        case .issues: return "문의"
        case .sponsor: return "후원하기"
        }
    }

    var url: URL {
        switch self {
        case .website: return URL(string: "https://bananapanya.com/apps/dachsniff/")!
        case .github: return URL(string: "https://github.com/bananapanya/dachsniff")!
        case .issues: return URL(string: "https://github.com/bananapanya/dachsniff/issues")!
        case .sponsor: return URL(string: "https://github.com/sponsors/splatoon-git")!
        }
    }
}
