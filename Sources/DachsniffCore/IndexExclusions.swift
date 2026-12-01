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

    func excludesDirectory(path: String, name: String) -> Bool {
        directoryNames.contains(name) || paths.contains(path)
    }

    func excludesDirectory(path: String) -> Bool {
        excludesDirectory(path: path, name: CanonicalPath.lastComponent(of: path))
    }
}
