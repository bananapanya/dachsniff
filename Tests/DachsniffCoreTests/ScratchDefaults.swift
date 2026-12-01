import Foundation

/// 테스트 전용 UserDefaults suite. 놓일 때 값과 plist 파일을 함께 지운다.
///
/// `removePersistentDomain`은 키만 비우고 `~/Library/Preferences/<suite>.plist`를 빈 파일로 남기므로,
/// 파일까지 지우지 않으면 테스트를 돌릴 때마다 plist가 쌓인다.
/// 테스트 도중에 놓이지 않도록 suite 구조체의 저장 프로퍼티로 두거나 `withExtendedLifetime`으로 감싼다.
final class ScratchDefaults {
    let suite = "dachsniff-test-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suite)!
    }

    deinit {
        defaults.removePersistentDomain(forName: suite)
        let preferences = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Preferences", isDirectory: true)
        try? FileManager.default.removeItem(at: preferences.appendingPathComponent("\(suite).plist"))
    }
}
