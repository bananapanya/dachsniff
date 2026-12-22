import Foundation

/// 기본 파일 뷰어 설정을 읽고 쓰는 시스템 쪽 창구. 실제 구현은 앱(`DefaultFileViewerService`)에 있다.
public protocol FileViewerPreferences: AnyObject {
    /// 전역 설정 `NSFileViewer`의 번들 ID. 설정한 적 없으면 nil.
    func globalFileViewer() -> String?
    /// nil이면 `NSFileViewer`를 지운다(`defaults delete -g NSFileViewer`).
    func setGlobalFileViewer(_ bundleID: String?)
    /// `public.folder`를 여는 기본 앱의 번들 ID.
    func folderHandler() -> String?
    /// `public.folder`의 기본 앱을 정한다. 시스템이 이 형식의 기본 앱 변경을 아예 받지 않으면 `FolderHandlerChangeRefused`를 던진다.
    func setFolderHandler(_ bundleID: String) async throws
    func isInstalled(bundleID: String) -> Bool
}

/// 시스템이 `public.folder`의 기본 앱 변경을 받지 않는다(macOS가 paramErr로 거절한다. Finder로 되돌리는 것도 거절한다).
/// 이때는 `NSFileViewer`만 Dachsniff로 두고, 폴더 열기는 계속 Finder가 맡는다.
public struct FolderHandlerChangeRefused: Error, Equatable {
    public init() {}
}

/// 지금 기본 뷰어 설정. 폴더 처리와 `NSFileViewer`가 모두 Dachsniff여야 "등록됨"이다.
/// 시스템이 폴더 기본 앱 변경을 막았으면(`folderHandlerLocked`) `NSFileViewer`만으로 "등록됨"이다.
public struct DefaultFileViewerStatus: Equatable {
    public var ownBundleID: String
    public var fileViewerBundleID: String?
    public var folderHandlerBundleID: String?
    /// 시스템이 폴더 기본 앱 변경을 거절한 적이 있다(등록할 때 알게 된다).
    public var folderHandlerLocked: Bool

    public init(ownBundleID: String, fileViewerBundleID: String?, folderHandlerBundleID: String?, folderHandlerLocked: Bool = false) {
        self.ownBundleID = ownBundleID
        self.fileViewerBundleID = fileViewerBundleID
        self.folderHandlerBundleID = folderHandlerBundleID
        self.folderHandlerLocked = folderHandlerLocked
    }

    public var isFileViewer: Bool { fileViewerBundleID == ownBundleID }
    public var isFolderHandler: Bool { folderHandlerBundleID == ownBundleID }
    public var isRegistered: Bool { isFileViewer && (isFolderHandler || folderHandlerLocked) }
    /// 둘 중 하나만 Dachsniff인 상태(직접 바꾸었거나 도중에 실패한 경우). 시스템이 막아 폴더만 Finder인 경우는 뺀다.
    public var isPartial: Bool { !isRegistered && (isFileViewer || isFolderHandler) }
}

/// 등록하기 전의 설정. "이전 설정 복원"가 이 값으로 되돌린다.
public struct DefaultFileViewerBackup: Codable, Equatable {
    /// 등록 전 `NSFileViewer`. nil이면 설정이 없었다(되돌릴 때 지운다).
    public var fileViewerBundleID: String?
    /// 등록 전 `public.folder` 기본 앱. nil이면 알 수 없어 Finder로 되돌린다.
    public var folderHandlerBundleID: String?
}

public enum DefaultFileViewerError: LocalizedError {
    case folderHandlerFailed(Error)

    public var errorDescription: String? {
        switch self {
        case .folderHandlerFailed(let error):
            return "폴더를 여는 기본 앱을 바꾸지 못했습니다: \(error.localizedDescription)"
        }
    }
}

/// 기본 파일 뷰어 등록과 복원. 이전 값을 기억해 두었다가 그대로 되돌린다.
///
/// 이전 값은 `backupDefaults`에 저장한다(앱을 다시 켜도 되돌릴 수 있다).
/// 이미 Dachsniff로 등록된 상태에서 다시 등록해도 백업을 덮어쓰지 않는다.
/// 메인 스레드에서 쓴다.
public final class DefaultFileViewerManager {
    public static let finderBundleID = "com.apple.finder"
    private static let backupKey = "defaultFileViewer.backup"
    private static let lockedKey = "defaultFileViewer.folderHandlerLocked"

    private let ownBundleID: String
    private let preferences: FileViewerPreferences
    private let backupDefaults: UserDefaults

    public init(ownBundleID: String, preferences: FileViewerPreferences, backupDefaults: UserDefaults) {
        self.ownBundleID = ownBundleID
        self.preferences = preferences
        self.backupDefaults = backupDefaults
    }

    public func status() -> DefaultFileViewerStatus {
        DefaultFileViewerStatus(
            ownBundleID: ownBundleID,
            fileViewerBundleID: preferences.globalFileViewer(),
            folderHandlerBundleID: preferences.folderHandler(),
            folderHandlerLocked: backupDefaults.bool(forKey: Self.lockedKey))
    }

    public var backup: DefaultFileViewerBackup? {
        backupDefaults.data(forKey: Self.backupKey).flatMap { try? JSONDecoder().decode(DefaultFileViewerBackup.self, from: $0) }
    }

    /// Dachsniff를 기본 파일 뷰어로 등록한다. 폴더 기본 앱 지정에 실패하면 `NSFileViewer`를 원래대로 돌려 놓고 던진다.
    /// 시스템이 폴더 기본 앱 변경을 아예 받지 않으면(`FolderHandlerChangeRefused`) `NSFileViewer`만 두고 성공으로 끝낸다.
    public func register() async throws {
        let current = status()
        if current.isRegistered { return }
        let previous = backup
        // 이미 Dachsniff인 쪽은 이전 백업의 값을 지킨다. 백업이 없으면 알 수 없으므로 nil(복원 때 기본값).
        saveBackup(DefaultFileViewerBackup(
            fileViewerBundleID: current.isFileViewer ? previous?.fileViewerBundleID : current.fileViewerBundleID,
            folderHandlerBundleID: current.isFolderHandler ? previous?.folderHandlerBundleID : current.folderHandlerBundleID))

        preferences.setGlobalFileViewer(ownBundleID)
        do {
            try await preferences.setFolderHandler(ownBundleID)
            backupDefaults.removeObject(forKey: Self.lockedKey)
        } catch is FolderHandlerChangeRefused {
            backupDefaults.set(true, forKey: Self.lockedKey)
        } catch {
            if !current.isFileViewer { preferences.setGlobalFileViewer(current.fileViewerBundleID) }
            if !current.isFolderHandler && !current.isFileViewer { clearBackup() }
            throw DefaultFileViewerError.folderHandlerFailed(error)
        }
    }

    /// 등록 전 설정으로 되돌린다. 백업이 없으면 Finder로 되돌린다(`NSFileViewer`는 지운다).
    /// 이전 앱이 지금 설치되어 있지 않아도 Finder로 되돌린다.
    public func restore() async throws {
        let saved = backup
        let viewer = saved?.fileViewerBundleID.flatMap { preferences.isInstalled(bundleID: $0) ? $0 : nil }
        preferences.setGlobalFileViewer(viewer)
        var handler = saved?.folderHandlerBundleID ?? Self.finderBundleID
        if handler == ownBundleID || !preferences.isInstalled(bundleID: handler) { handler = Self.finderBundleID }
        if status().folderHandlerBundleID != handler {
            do {
                try await preferences.setFolderHandler(handler)
            } catch is FolderHandlerChangeRefused {
                // 시스템이 막았으면 바꿀 수 없으므로 그대로 둔다(NSFileViewer는 이미 되돌렸다).
            } catch {
                throw DefaultFileViewerError.folderHandlerFailed(error)
            }
        }
        clearBackup()
    }

    private func saveBackup(_ backup: DefaultFileViewerBackup) {
        guard let data = try? JSONEncoder().encode(backup) else { return }
        backupDefaults.set(data, forKey: Self.backupKey)
    }

    private func clearBackup() {
        backupDefaults.removeObject(forKey: Self.backupKey)
    }
}
