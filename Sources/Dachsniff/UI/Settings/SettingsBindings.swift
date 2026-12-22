import AppKit
import DachsniffCore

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
                .map(SettingsUI.appDisplayName) ?? current
            choices.append(TerminalChoice(bundleID: current, name: name))
        }
        return choices
    }
}

/// 검색 탭의 실제 연결: 앱에 하나인 퀵서치 색인(`SearchIndexService`). 제외 폴더와 볼륨 색인 켜기는 색인이 쓰는 저장소
/// (`SearchSettingsStore`) 하나에만 있다. 제외 폴더를 바꾸면 색인이 새 설정으로 다시 만들어지고, 볼륨 켜기는 볼륨만 넣고 뺀다.
final class SearchSettingsBinding: SearchSettingsControlling {
    var onIndexStatusChange: (() -> Void)?

    private let index: SearchIndexService
    private var observation: Observation?

    init(index: SearchIndexService) {
        self.index = index
        observation = index.observeStatus { [weak self] _ in self?.onIndexStatusChange?() }
    }

    var indexStatusText: String {
        index.isStarted ? IndexStatusText.describe(index.status) : "빠른 검색을 열면 색인을 시작합니다."
    }
    var indexedVolumesText: String? {
        IndexStatusText.indexedVolumes(index.status, name: index.volumeDisplayName(forPath:))
    }
    var excludedFolders: [URL] { index.excludedFolders }

    var indexesExternalVolumes: Bool {
        get { index.indexesExternalVolumes }
        set { index.indexesExternalVolumes = newValue }
    }

    var indexesNetworkVolumes: Bool {
        get { index.indexesNetworkVolumes }
        set { index.indexesNetworkVolumes = newValue }
    }

    func addExcludedFolders(_ folders: [URL], completion: @escaping () -> Void) {
        index.addExcludedFolders(folders, completion: completion)
    }
    func removeExcludedFolder(_ folder: URL) { index.removeExcludedFolder(folder) }
    func rebuildIndex() { index.rebuild() }
}
