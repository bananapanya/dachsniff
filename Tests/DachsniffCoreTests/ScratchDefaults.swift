import Foundation

/// 테스트 전용 UserDefaults suite. 임시 폴더의 파일에 두고, 놓일 때 지운다.
///
/// 이름만 준 suite는 `~/Library/Preferences`에 생긴다. 지워도 설정 데몬이 뒤늦게 빈 plist를 다시 써서
/// 테스트를 돌릴 때마다 사용자의 폴더에 쌓이므로, 경로를 준다.
/// 테스트 도중에 놓이지 않도록 suite 구조체의 저장 프로퍼티로 두거나 `withExtendedLifetime`으로 감싼다.
final class ScratchDefaults {
    let suite = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-test-\(UUID().uuidString)").path
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suite)!
    }

    deinit {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }
}
