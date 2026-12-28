/// 보호된 파일을 열어 본 결과로 전체 디스크 접근 권한이 있는지 판단한다.
///
/// macOS 27.3부터 사용자가 전체 대신 폴더 몇 개만 허용할 수 있다. 그때 홈 폴더의 파일(`~/Library/Safari` 등)이 열리는 것은
/// 그 폴더만 허용했다는 뜻일 수 있어, 시스템 파일이 있으면 그 결과를 따른다.
public enum FullDiskAccessProbe {
    public enum Outcome: Equatable, Sendable {
        case opened, denied, missing
    }

    /// - Parameters:
    ///   - system: 시스템 폴더에 있는 보호된 파일의 결과.
    ///   - user: 홈 폴더에 있는 보호된 파일의 결과. 시스템 파일로 정해지면 열어 보지 않는다("매번 묻기"로 허용한 폴더면 물을 수 있다).
    ///   - allowsFolderGrants: 폴더별 허용이 있는 macOS인지(27.3 이상).
    public static func isGranted(system: [Outcome], user: () -> [Outcome], allowsFolderGrants: Bool) -> Bool {
        if system.contains(.opened) { return true }
        if allowsFolderGrants, system.contains(.denied) { return false }
        return user().contains(.opened)
    }
}
