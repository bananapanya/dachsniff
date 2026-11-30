import Foundation

/// "다음으로 열기" 목록에 넣을 응용 프로그램 하나.
public struct OpenWithApp: Equatable {
    public let url: URL
    public let bundleID: String?
    public let name: String
    public let version: String?

    public init(url: URL, bundleID: String?, name: String, version: String?) {
        self.url = url
        self.bundleID = bundleID
        self.name = name
        self.version = version
    }

    /// 같은 앱을 가리키는 키. 번들 ID가 없으면 경로로 구별한다.
    var identity: String {
        bundleID?.lowercased() ?? url.standardizedFileURL.path
    }
}

/// 메뉴에 그릴 항목 하나.
public struct OpenWithEntry: Equatable {
    public let app: OpenWithApp
    public let isDefault: Bool
    /// 메뉴에 보이는 이름. 기본 앱은 "(기본)", 이름이 같은 앱끼리는 버전이 붙는다.
    public let title: String
}

/// 선택한 파일들에 쓸 수 있는 앱 목록을 Finder처럼 정리한다.
public enum OpenWithAppList {
    /// 기본 앱을 맨 앞에, 나머지는 이름순으로. 번들 ID(없으면 경로)가 같은 앱은 하나만 둔다.
    /// 이름이 같은 앱이 둘 이상이면 버전(없으면 들어 있는 폴더 이름)을 붙여 구별한다.
    public static func entries(defaultApp: OpenWithApp?, candidates: [OpenWithApp]) -> [OpenWithEntry] {
        var seen = Set<String>()
        var ordered: [(app: OpenWithApp, isDefault: Bool)] = []
        if let defaultApp, seen.insert(defaultApp.identity).inserted {
            ordered.append((defaultApp, true))
        }
        let others = candidates
            .filter { seen.insert($0.identity).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        ordered += others.map { ($0, false) }

        var nameCounts: [String: Int] = [:]
        for entry in ordered { nameCounts[entry.app.name.lowercased(), default: 0] += 1 }

        return ordered.map { app, isDefault in
            var title = app.name
            if nameCounts[app.name.lowercased(), default: 0] > 1 {
                title += " (\(disambiguator(for: app)))"
            }
            if isDefault { title += " (기본)" }
            return OpenWithEntry(app: app, isDefault: isDefault, title: title)
        }
    }

    /// 파일마다 열 수 있는 앱 목록의 교집합(경로 기준). 순서는 첫 목록을 따른다.
    /// 파일이 없으면 빈 목록이다.
    public static func commonApplications(_ lists: [[URL]]) -> [URL] {
        guard let first = lists.first else { return [] }
        let others = lists.dropFirst().map { Set($0.map(key)) }
        var seen = Set<String>()
        return first.filter { url in
            let id = key(url)
            return seen.insert(id).inserted && others.allSatisfy { $0.contains(id) }
        }
    }

    /// 모든 파일의 기본 앱이 같을 때만 그 앱. 하나라도 다르거나 없으면 nil.
    public static func commonDefault(_ defaults: [URL?]) -> URL? {
        guard let first = defaults.first, let url = first else { return nil }
        return defaults.allSatisfy { $0.map(key) == key(url) } ? url : nil
    }

    private static func disambiguator(for app: OpenWithApp) -> String {
        if let version = app.version, !version.isEmpty { return version }
        return app.url.deletingLastPathComponent().lastPathComponent
    }

    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.path
    }
}
