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

    /// 실행한 뒤 사용자에게 권할 일.
    public enum Advice: Equatable {
        /// 그대로 실행한다.
        case run
        /// 이미 응용 프로그램 폴더에 있는데 격리 표시 때문에 임시 사본으로 실행됐다. 표시를 지우고 그 자리에서 다시 연다.
        case reopenInPlace
        /// 같거나 더 높은 버전이 설치되어 있다. 그것을 연다.
        case openInstalled
        /// 응용 프로그램 폴더로 옮긴다.
        case move
    }

    /// - Parameters:
    ///   - originalPath: 임시 사본으로 실행됐으면 사용자가 실제로 연 자리. 알 수 없으면 nil.
    ///   - installed: 응용 프로그램 폴더에 있는 사본의 버전. 없으면 nil.
    ///   - current: 실행 중인 버전.
    public static func advice(
        bundlePath: String, originalPath: String?, home: String, isOnReadOnlyVolume: Bool,
        installed: AppVersion?, current: AppVersion?
    ) -> Advice {
        guard classify(bundlePath: bundlePath, home: home, isOnReadOnlyVolume: isOnReadOnlyVolume) == .misplaced else { return .run }
        // 설치된 자리의 앱에 "설치된 앱 열기"를 권하면 열 때마다 같은 안내가 반복된다.
        if isTranslocated(bundlePath), let originalPath,
           classify(bundlePath: originalPath, home: home, isOnReadOnlyVolume: false) == .installed {
            return .reopenInPlace
        }
        if let installed, let current, installed >= current { return .openInstalled }
        return .move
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
