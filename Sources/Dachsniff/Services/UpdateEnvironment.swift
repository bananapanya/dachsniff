import Foundation
import DachsniffCore

/// 지금 실행에서 업데이트할 수 있는지와 지금 버전.
enum UpdateEnvironment {
    static var currentVersion: AppVersion? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init)
    }

    static var systemVersion: AppVersion {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return AppVersion("\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)")!
    }

    static var installer: UpdateInstaller {
        UpdateInstaller(
            target: Bundle.main.bundleURL, directory: AppStorage.directory.appendingPathComponent("Update", isDirectory: true))
    }

    /// 업데이트할 수 없으면 이유(한국어). 할 수 있으면 nil.
    static let problem: String? = {
        let url = Bundle.main.bundleURL
        guard !DebugSnapshot.isActive, url.pathExtension == "app", currentVersion != nil, UpdateSignature.isRunningReleaseBuild else {
            return "개발용 빌드에서는 자동 설치를 지원하지 않습니다."
        }
        let folders = ["/Applications/", NSHomeDirectory() + "/Applications/"]
        guard folders.contains(where: { url.path.hasPrefix($0) }) else {
            return "응용 프로그램 폴더로 옮긴 뒤 다시 실행하면 업데이트할 수 있습니다."
        }
        let files = FileManager.default
        guard files.isWritableFile(atPath: url.path), files.isWritableFile(atPath: url.deletingLastPathComponent().path) else {
            return "앱을 업데이트할 권한이 없습니다. 관리자 계정으로 새 버전을 설치하세요."
        }
        return nil
    }()
}
