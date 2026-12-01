import Foundation

/// 이동 메뉴의 고정 목적지(Finder의 이동 메뉴와 같은 곳). 단축키는 메뉴가 정한다.
public enum GoDestination: String, CaseIterable {
    case documents
    case desktop
    case downloads
    case home
    case computer
    case iCloudDrive
    case applications
    case utilities

    public var title: String {
        switch self {
        case .documents: return "문서"
        case .desktop: return "데스크탑"
        case .downloads: return "다운로드"
        case .home: return "홈"
        case .computer: return "컴퓨터"
        case .iCloudDrive: return "iCloud Drive"
        case .applications: return "응용 프로그램"
        case .utilities: return "유틸리티"
        }
    }

    /// 목적지 폴더.
    /// - 컴퓨터: 이 앱에는 Finder의 "컴퓨터" 화면(볼륨 모음)이 없어 마운트된 볼륨이 모인 `/Volumes`를 연다.
    /// - iCloud Drive: 이 Mac에 내려받는 iCloud Drive의 실제 폴더. iCloud Drive를 켜지 않았으면 없다.
    /// - 유틸리티: Finder와 같은 `/Applications/Utilities`(시스템 유틸리티는 `/System/Applications/Utilities`에도 있다).
    public func url(home: URL) -> URL {
        switch self {
        case .documents: return home.appendingPathComponent("Documents", isDirectory: true)
        case .desktop: return home.appendingPathComponent("Desktop", isDirectory: true)
        case .downloads: return home.appendingPathComponent("Downloads", isDirectory: true)
        case .home: return home
        case .computer: return URL(fileURLWithPath: "/Volumes", isDirectory: true)
        case .iCloudDrive: return home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        case .applications: return URL(fileURLWithPath: "/Applications", isDirectory: true)
        case .utilities: return URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true)
        }
    }

    /// 메뉴를 켤지: 목적지 폴더가 있어야 한다(iCloud Drive를 쓰지 않는 Mac 등).
    public func isAvailable(home: URL, directoryExists: (URL) -> Bool) -> Bool {
        directoryExists(url(home: home))
    }

    /// 메뉴 항목의 `tag`(1부터)로 찾는다.
    public init?(menuTag: Int) {
        let all = Self.allCases
        guard all.indices.contains(menuTag - 1) else { return nil }
        self = all[menuTag - 1]
    }

    public var menuTag: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }
}
