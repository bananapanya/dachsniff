import Foundation

/// 옛 번들 ID(`AppIdentity.legacyBundleID`)에 묶인 설정을 새 번들 ID로 한 번 옮긴다.
///
/// - UserDefaults: 새 쪽에 없는 키만 옮긴다.
/// - `NSFileViewer`("Finder에서 보기"를 받을 앱): 옛 번들 ID면 새것으로 바꾼다. 그대로 두면 없는 앱을 가리킨다.
/// - 개인정보 보호 권한과 로그인 항목은 앱이 옮길 수 없다. 다시 켜도록 안내 창을 한 번 더 띄우려고 "안내 창을 보였음"은 옮기지 않는다.
///
/// Application Support의 상태 파일은 번들 ID와 무관한 `Dachsniff` 폴더에 있어 옮기지 않아도 된다.
public struct BundleIDMigration {
    public static let doneKey = "migratedFromLegacyBundleID"
    /// 옮기지 않는 키(`SetupAssistantWindowController.shownKey`).
    public static let skippedKeys: Set<String> = ["SetupAssistantShown"]

    private let defaults: UserDefaults
    private let domain: String
    private let legacyDomain: String
    private let viewer: FileViewerPreferences

    /// - Parameter domain: `defaults`가 저장하는 도메인 이름(앱이면 번들 ID).
    public init(
        defaults: UserDefaults, domain: String = AppIdentity.bundleID,
        legacyDomain: String = AppIdentity.legacyBundleID, viewer: FileViewerPreferences
    ) {
        self.defaults = defaults
        self.domain = domain
        self.legacyDomain = legacyDomain
        self.viewer = viewer
    }

    /// 이미 옮겼으면 아무것도 하지 않는다. 설정을 읽는 것이 생기기 전에 부른다.
    public func runIfNeeded() {
        guard !defaults.bool(forKey: Self.doneKey) else { return }
        // `object(forKey:)`는 전역 도메인까지 찾으므로 이 앱의 도메인만 본다.
        let current = defaults.persistentDomain(forName: domain) ?? [:]
        for (key, value) in defaults.persistentDomain(forName: legacyDomain) ?? [:]
        where current[key] == nil && !Self.skippedKeys.contains(key) {
            defaults.set(value, forKey: key)
        }
        if viewer.globalFileViewer() == legacyDomain { viewer.setGlobalFileViewer(domain) }
        defaults.set(true, forKey: Self.doneKey)
    }
}
