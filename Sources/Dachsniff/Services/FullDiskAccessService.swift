import AppKit
import Darwin
import DachsniffCore

/// 전체 디스크 접근 권한(시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한).
///
/// 앱이 권한을 요청하거나 확인하는 API는 없다. 사용자가 시스템 설정에서 켜야 하므로 그 화면을 열어 주고, 켜졌는지는 이 권한이 있어야만
/// 읽히는 파일을 열어 보아 판단한다(`FullDiskAccessProbe`). 여는 것만 하고 내용은 읽지 않으며, 권한이 없으면 묻는 창 없이 거부된다.
/// 권한은 앱을 다시 열어야 반영될 수 있다(시스템 설정이 "종료 후 다시 열기"를 물을 수 있다).
struct FullDiskAccessService {
    /// 시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한.
    /// 예전 주소(`com.apple.preference.security?Privacy_AllFiles`)는 macOS 27.3에서 지원이 끝났다. 27.3에서는 이 주소도
    /// 개인정보 보호 및 보안까지만 열릴 수 있어, 안내 문장에 그다음에 고를 항목을 함께 적는다.
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")!

    /// 사용자가 전체 대신 폴더 몇 개만 허용할 수 있고, 앱을 + 버튼으로 직접 추가해야 하는지.
    static var allowsFolderGrants: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    private static var systemPaths: [String] {
        let timeMachine = "/Library/Preferences/com.apple.TimeMachine.plist"
        // macOS 27부터는 권한이 있어도 앱이 TCC 데이터베이스를 직접 열 수 없다.
        if #available(macOS 27, *) { return [timeMachine] }
        return ["/Library/Application Support/com.apple.TCC/TCC.db", timeMachine]
    }

    private static var userPaths: [String] {
        ["/Library/Application Support/com.apple.TCC/TCC.db", "/Library/Safari/Bookmarks.plist"].map { NSHomeDirectory() + $0 }
    }

    var isGranted: Bool {
        FullDiskAccessProbe.isGranted(
            system: Self.systemPaths.map(Self.probe),
            user: { Self.userPaths.map(Self.probe) },
            allowsFolderGrants: Self.allowsFolderGrants
        )
    }

    private static func probe(_ path: String) -> FullDiskAccessProbe.Outcome {
        let descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return errno == ENOENT ? .missing : .denied }
        close(descriptor)
        return .opened
    }

    func openSystemSettings() {
        NSWorkspace.shared.open(Self.settingsURL)
    }
}
