import Foundation

/// 실행 중인 앱 번들이 어디에 있는지. 설치를 잘못한 경우(DMG에서 바로 실행, 다운로드 폴더에서 실행)를 알아보려고 쓴다.
public enum InstallLocation: Equatable {
    /// `/Applications`나 `~/Applications` 안. 자동 업데이트가 되는 곳.
    case installed
    /// 옮겨야 하는 곳: 내려받은 DMG(읽기 전용 볼륨), 다운로드 폴더, macOS가 격리해 임시로 옮겨 실행한 사본(App Translocation).
    case misplaced
    /// 그 밖(개발용 빌드 폴더 등). 묻지 않는다.
    case other

    /// - Parameters:
    ///   - bundlePath: 앱 번들 경로.
    ///   - isOnReadOnlyVolume: 번들이 있는 볼륨이 읽기 전용인지(DMG는 읽기 전용으로 붙는다).
    public static func classify(bundlePath: String, home: String, isOnReadOnlyVolume: Bool) -> InstallLocation {
        let path = (bundlePath as NSString).standardizingPath
        let home = (home as NSString).standardizingPath
        if isTranslocated(path) { return .misplaced }
        if isInside(path, "/Applications") || isInside(path, home + "/Applications") { return .installed }
        if isOnReadOnlyVolume && isInside(path, "/Volumes") { return .misplaced }
        if isInside(path, home + "/Downloads") { return .misplaced }
        return .other
    }

    /// 격리된 앱을 옮기지 않고 열면 macOS가 무작위 경로의 읽기 전용 사본으로 실행한다. 그 사본은 업데이트할 수 없다.
    public static func isTranslocated(_ path: String) -> Bool {
        path.contains("/AppTranslocation/")
    }

    /// DMG 안에서 실행 중이면 그 볼륨의 경로(`/Volumes/이름`). 아니면 nil.
    public static func volumeRoot(of bundlePath: String) -> String? {
        let parts = (bundlePath as NSString).standardizingPath.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 3, parts[0] == "Volumes" else { return nil }
        return "/Volumes/" + parts[1]
    }

    private static func isInside(_ path: String, _ folder: String) -> Bool {
        path.hasPrefix(folder + "/")
    }
}
