import AppKit
import FinderPlusCore

/// 터미널 앱 설정. `BrowserSettings.terminalBundleID`와 같은 키(`terminalBundleID`)를 읽고 쓴다.
/// `BrowserSettings`에 setter가 없어서 여기서 같은 UserDefaults 키에 직접 쓴다(읽는 쪽은 그대로 동작한다).
final class DefaultsTerminalSettings: TerminalSettingsControlling {
    private static let key = "terminalBundleID"
    private static let known: [TerminalChoice] = [
        TerminalChoice(bundleID: "com.apple.Terminal", name: "터미널"),
        TerminalChoice(bundleID: "com.googlecode.iterm2", name: "iTerm2"),
        TerminalChoice(bundleID: "dev.warp.Warp-Stable", name: "Warp"),
        TerminalChoice(bundleID: "com.mitchellh.ghostty", name: "Ghostty"),
        TerminalChoice(bundleID: "net.kovidgoyal.kitty", name: "kitty"),
        TerminalChoice(bundleID: "org.alacritty", name: "Alacritty"),
        TerminalChoice(bundleID: "com.github.wez.wezterm", name: "WezTerm"),
        TerminalChoice(bundleID: "co.zeit.hyper", name: "Hyper"),
    ]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppStorage.defaults) {
        self.defaults = defaults
    }

    var terminalBundleID: String {
        get { defaults.string(forKey: Self.key) ?? "com.apple.Terminal" }
        set { defaults.set(newValue, forKey: Self.key) }
    }

    /// 설치된 알려진 터미널과, 지금 설정된 앱(목록에 없어도).
    var availableTerminals: [TerminalChoice] {
        var choices = Self.known.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
        let current = terminalBundleID
        if !choices.contains(where: { $0.bundleID == current }) {
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: current)
                .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? current
            choices.append(TerminalChoice(bundleID: current, name: name))
        }
        return choices
    }
}

/// 검색 탭의 실제 연결. 제외 폴더는 `SearchSettingsStore`가 저장하고, 색인 상태와 다시 만들기는 앱이 클로저로 넘긴다.
/// 색인 상태가 바뀌면 `notifyIndexStatusChanged()`를 부른다.
final class SearchSettingsBinding: SearchSettingsControlling {
    var onIndexStatusChange: (() -> Void)?

    private let store: SearchSettingsStore
    private let statusText: () -> String
    private let rebuild: () -> Void

    init(store: SearchSettingsStore, indexStatusText: @escaping () -> String, rebuildIndex: @escaping () -> Void) {
        self.store = store
        self.statusText = indexStatusText
        self.rebuild = rebuildIndex
    }

    var indexStatusText: String { statusText() }
    var excludedFolders: [URL] { store.excludedFolders }

    func addExcludedFolder(_ folder: URL) -> Bool { store.addExcludedFolder(folder) }
    func removeExcludedFolder(_ folder: URL) { store.removeExcludedFolder(folder) }
    func rebuildIndex() { rebuild() }

    func notifyIndexStatusChanged() {
        onIndexStatusChange?()
    }
}
