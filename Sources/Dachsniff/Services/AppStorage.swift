import Foundation
import DachsniffCore

extension BrowserLibrary {
    static let shared = BrowserLibrary(defaults: AppStorage.defaults)
}

/// 앱이 상태 파일(레이아웃, 즐겨찾기, 색인 등)을 두는 위치.
enum AppStorage {
    /// 상태 파일을 두는 폴더. 없으면 만든다.
    /// 스냅샷 모드에서는 임시 폴더를 써서 사용자의 실제 상태를 읽지도 쓰지도 않는다.
    static let directory: URL = {
        let base: URL
        if DebugSnapshot.isActive {
            base = FileManager.default.temporaryDirectory
                .appendingPathComponent("DachsniffSnapshot-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            base = support.appendingPathComponent("Dachsniff", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // 남겨 두면 같은 번호를 받은 나중의 스냅샷이 옛 설정을 읽는다.
        if DebugSnapshot.isActive { DebugSnapshot.atExit { try? FileManager.default.removeItem(at: base) } }
        return base
    }()

    /// 상태 파일 하나의 위치. 예: `AppStorage.fileURL("favorites.json")`
    static func fileURL(_ name: String) -> URL {
        directory.appendingPathComponent(name, isDirectory: false)
    }

    /// 설정용 UserDefaults. 스냅샷 모드에서는 이 프로세스의 임시 폴더에 둔다.
    /// 이름 하나를 나눠 쓰면 동시에 띄운 스냅샷끼리 외관과 기록을 덮어쓴다.
    static let defaults: UserDefaults = {
        guard DebugSnapshot.isActive else { return .standard }
        return UserDefaults(suiteName: fileURL("defaults").path) ?? .standard
    }()
}
