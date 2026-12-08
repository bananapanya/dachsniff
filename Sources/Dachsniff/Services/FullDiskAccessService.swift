import AppKit
import Darwin

/// 전체 디스크 접근 권한(시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한).
///
/// 앱이 권한을 요청하는 API는 없다. 사용자가 시스템 설정에서 켜야 하므로 그 화면을 열어 주고, 켜졌는지는 이 권한이 있어야만
/// 읽히는 파일을 열어 보아 판단한다. 여는 것만 하고 내용은 읽지 않으며, 권한이 없으면 묻는 창 없이 거부된다.
/// 권한은 앱을 다시 열어야 반영될 수 있다(시스템 설정이 "종료 후 다시 열기"를 물을 수 있다).
struct FullDiskAccessService {
    /// 시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    /// 이 권한이 있어야 열리는 파일들. 하나라도 열리면 권한이 있다.
    /// macOS 버전이나 쓰는 앱에 따라 없는 파일이 있어(macOS 27에는 사용자 TCC 데이터베이스가 없다) 여럿을 본다.
    private static var probePaths: [String] {
        [
            "/Library/Application Support/com.apple.TCC/TCC.db",
            "/Library/Preferences/com.apple.TimeMachine.plist",
            NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db",
            NSHomeDirectory() + "/Library/Safari/Bookmarks.plist",
        ]
    }

    var isGranted: Bool {
        Self.probePaths.contains { path in
            let descriptor = open(path, O_RDONLY | O_CLOEXEC)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }
    }

    func openSystemSettings() {
        NSWorkspace.shared.open(Self.settingsURL)
    }
}
