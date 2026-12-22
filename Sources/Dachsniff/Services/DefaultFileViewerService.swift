import AppKit
import UniformTypeIdentifiers
import DachsniffCore

/// 기본 파일 뷰어 등록의 시스템 쪽 구현(`FileViewerPreferences`).
///
/// 바꾸는 것은 두 가지다.
/// - `NSFileViewer`(전역 기본값, `defaults write -g NSFileViewer`): `NSWorkspace.activateFileViewerSelecting`
///   (다른 앱의 "Finder에서 보기" 대부분)의 요청이 보내질 앱을 정한다.
/// - `public.folder`의 Launch Services 기본 앱(`NSWorkspace.setDefaultApplication`): 다른 앱이나 `open` 명령이
///   폴더를 열 때(`NSWorkspace.open(folderURL)`) 어느 앱으로 열지 정한다.
///
/// 바꾸지 못하는 것(docs/ROADMAP.md "동등이 불가능한 것"): 데스크탑 아이콘과 Dock의 Finder 아이콘은 Finder 프로세스가 맡고,
/// Finder에 직접 Apple 이벤트를 보내거나 Finder를 이름으로 실행하는 앱, "Finder에서 보기"를 자체 구현한 앱은 계속 Finder로 간다.
/// Finder는 항상 실행 중이다. 이 설정으로 끌 수 없다.
/// 이 Mac(macOS 27)에서는 `public.folder`의 기본 앱 변경을 시스템이 paramErr(-50)로 거절한다. `NSWorkspace.setDefaultApplication`도,
/// `LSSetDefaultRoleHandlerForContentType`도, 대상이 Finder여도 마찬가지다(2026-12-04 확인). 그때는 `FolderHandlerChangeRefused`를 던져
/// `NSFileViewer`만 등록한다.
final class SystemFileViewerPreferences: FileViewerPreferences {
    static let fileViewerKey = "NSFileViewer" as CFString

    /// 이 프로세스에서만 덮어쓴 값(`ExternalLauncher.keepFinderAsViewer`)이 아니라 전역 값을 읽는다.
    func globalFileViewer() -> String? {
        CFPreferencesCopyValue(Self.fileViewerKey, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
    }

    func setGlobalFileViewer(_ bundleID: String?) {
        CFPreferencesSetValue(Self.fileViewerKey, bundleID as CFString?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    func folderHandler() -> String? {
        NSWorkspace.shared.urlForApplication(toOpen: UTType.folder).flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    func setFolderHandler(_ bundleID: String) async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "앱을 찾을 수 없습니다: \(bundleID)"])
        }
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: url, toOpen: UTType.folder)
        } catch {
            if Self.isParamError(error) { throw FolderHandlerChangeRefused() }
            throw error
        }
    }

    /// 시스템이 형식 자체를 받지 않을 때의 오류: NSCocoaErrorDomain 256 아래의 OSStatus -50(paramErr).
    private static func isParamError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSOSStatusErrorDomain && nsError.code == paramErr { return true }
        guard let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError else { return false }
        return underlying.domain == NSOSStatusErrorDomain && underlying.code == paramErr
    }

    func isInstalled(bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }
}

/// 설정 화면이 쓰는 창구. 등록과 복원은 `DefaultFileViewerManager`가 이전 값을 기억하며 한다.
/// `status`는 읽기만 하므로 부작용이 없다. `register`/`restore`만 시스템 설정을 바꾼다.
final class DefaultFileViewerService: DefaultViewerControlling {
    private let manager: DefaultFileViewerManager

    init(ownBundleID: String = Bundle.main.bundleIdentifier ?? AppIdentity.bundleID,
         preferences: FileViewerPreferences = SystemFileViewerPreferences(),
         backupDefaults: UserDefaults = AppStorage.defaults) {
        manager = DefaultFileViewerManager(ownBundleID: ownBundleID, preferences: preferences, backupDefaults: backupDefaults)
    }

    var status: DefaultFileViewerStatus { manager.status() }
    func register() async throws { try await manager.register() }
    func restore() async throws { try await manager.restore() }
}
