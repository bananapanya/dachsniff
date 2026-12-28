import Foundation

/// 색인하지 않을 폴더. 제외한 폴더는 그 자신도 아래 항목도 인덱스에 넣지 않는다.
///
/// 경로 규칙은 그 경로와 정확히 같은 폴더를 만날 때만 적용한다. 그래서 루트가 제외 경로 안에 있으면
/// (예: 테스트의 임시 폴더) 그 루트 아래는 평소대로 색인한다.
public struct IndexExclusions: Equatable {
    /// 실제 경로(심볼릭 링크가 풀린 형태)로 준다.
    public var paths: Set<String>
    /// 어디에 있든 이 이름의 폴더는 뺀다.
    public var directoryNames: Set<String>

    public init(paths: Set<String> = [], directoryNames: Set<String> = []) {
        self.paths = Set(paths.map(CanonicalPath.trimmed))
        self.directoryNames = directoryNames
    }

    public static let none = IndexExclusions()

    /// 순수한 잡음이거나 권한 때문에 읽을 수 없는 시스템 경로.
    public static let `default` = IndexExclusions(
        paths: [
            "/dev",
            "/cores",
            "/private/var/vm",
            "/private/var/db",
            "/private/var/folders",
            "/private/var/run",
            "/System/Volumes",
            "/Volumes",
            "/.vol",
            "/.Spotlight-V100",
            "/.fseventsd",
            "/.DocumentRevisions-V100",
            "/.PKInstallSandboxManager-SystemSoftware",
        ],
        directoryNames: [
            ".Spotlight-V100",
            ".fseventsd",
            ".DocumentRevisions-V100",
            ".TemporaryItems",
            ".MobileBackups",
        ]
    )

    /// 전체 디스크 접근 권한이 없을 때 더 빼는 폴더. 열면 macOS가 권한을 묻는 창을 띄우는 곳들이다. 특히 다른 앱의 데이터
    /// (`Containers`)는 허용해도 앱을 다시 켜면 또 묻는다(macOS 27부터는 묻지 않고 거부한다). 권한이 있으면 묻지 않으므로 빼지 않는다.
    /// 데스크탑·문서·다운로드도 묻지만 한 번뿐이고 검색에 꼭 필요해 남긴다.
    public static func promptingPaths(home: String) -> Set<String> {
        let home = CanonicalPath.trimmed(home)
        return Set([
            "Library/Containers",
            "Library/Group Containers",
            "Library/Daemon Containers",
            "Library/Application Support/AddressBook",
            "Library/Calendars",
            "Library/Reminders",
            "Pictures/Photos Library.photoslibrary",
            "Pictures/사진 보관함.photoslibrary",
        ].map { "\(home)/\($0)" })
    }

    /// `path`가 제외 폴더의 안(자신은 빼고)에 있는지. 제외 폴더 안에 루트가 있으면 그 루트 아래는 제외가 아니다.
    func coversContents(_ path: String, roots: [String]) -> Bool {
        guard !paths.isEmpty else { return false }
        var ancestor = CanonicalPath.parent(of: path)
        while let current = ancestor, current != "/" {
            if paths.contains(current) {
                return !roots.contains {
                    CanonicalPath.isSameOrDescendant($0, of: current) && CanonicalPath.isSameOrDescendant(path, of: $0)
                }
            }
            ancestor = CanonicalPath.parent(of: current)
        }
        return false
    }

    func excludesDirectory(path: String, name: String) -> Bool {
        directoryNames.contains(name) || paths.contains(path)
    }

    func excludesDirectory(path: String) -> Bool {
        excludesDirectory(path: path, name: CanonicalPath.lastComponent(of: path))
    }
}
