import Foundation

/// 칸 안 검색 중 상태 줄에 보일 문장.
public enum PaneSearchStatusText {
    /// 찾은 수와 진행 상태. 예: "검색 중… 12개", "12개 찾음", "5000개 찾음 · 더 있을 수 있음".
    public static func summary(count: Int, isSearching: Bool, isCapped: Bool) -> String {
        if isSearching { return "검색 중… \(count)개" }
        if count == 0 { return "찾은 항목 없음" }
        if isCapped { return "\(count)개 찾음 · 더 있을 수 있음(처음 \(count)개만 표시)" }
        return "\(count)개 찾음"
    }

    /// 선택을 덧붙인다. 하나를 골랐으면 그 항목이 있는 곳을, 여럿이면 수를 적는다.
    public static func withSelection(_ summary: String, selectedCount: Int, location: String?) -> String {
        switch selectedCount {
        case 0: return summary
        case 1: return location.map { "\(summary) · 위치: \($0)" } ?? summary
        default: return "\(summary) · \(selectedCount)개 선택"
        }
    }

    /// 항목이 있는 폴더를 짧게 적는다.
    /// - 범위 폴더 아래면 범위 폴더 이름부터: "검색/프로젝트/자료".
    /// - 홈 아래면 "~/문서/자료", 그 밖은 전체 경로.
    /// - Parameters:
    ///   - parentPath: 항목이 들어 있는 폴더의 경로.
    ///   - basePaths: 범위 폴더를 가리키는 경로들(사용자가 연 형태와 실제 경로가 다를 수 있다). 없으면 빈 배열.
    ///   - home: 홈 폴더 경로.
    public static func location(ofParent parentPath: String, basePaths: [String], home: String) -> String {
        let parent = trimmed(parentPath)
        for base in basePaths.map(trimmed) where !base.isEmpty {
            let name = (base as NSString).lastPathComponent
            if parent == base { return name }
            if parent.hasPrefix(base + "/") {
                return name + parent.dropFirst(base.count)
            }
        }
        let homePath = trimmed(home)
        if !homePath.isEmpty, homePath != "/" {
            if parent == homePath { return "~" }
            if parent.hasPrefix(homePath + "/") { return "~" + parent.dropFirst(homePath.count) }
        }
        return parent
    }

    private static func trimmed(_ path: String) -> String {
        guard path.count > 1, path.hasSuffix("/") else { return path }
        return String(path.dropLast())
    }
}
