import Foundation

/// UserDefaults에 저장하는 사용자 설정.
struct BrowserSettings {
    private enum Key {
        static let showHiddenFiles = "showHiddenFiles"
        static let terminalBundleID = "terminalBundleID"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppStorage.defaults) {
        self.defaults = defaults
    }

    var showHiddenFiles: Bool {
        get { defaults.bool(forKey: Key.showHiddenFiles) }
        nonmutating set { defaults.set(newValue, forKey: Key.showHiddenFiles) }
    }

    /// 터미널 앱의 번들 ID. iTerm2를 쓰려면 다음을 실행한다.
    /// `defaults write local.finderplus.FinderPlus terminalBundleID com.googlecode.iterm2`
    var terminalBundleID: String {
        defaults.string(forKey: Key.terminalBundleID) ?? "com.apple.Terminal"
    }
}
