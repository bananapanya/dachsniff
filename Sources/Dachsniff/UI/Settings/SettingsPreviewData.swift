import Foundation
import DachsniffCore

/// 시스템을 건드리지 않는 가짜 구현. 설정 창을 미리 보거나 화면을 확인할 때 쓴다.
enum SettingsPreviewData {
    static func environment() -> SettingsEnvironment {
        SettingsEnvironment(
            terminal: FakeTerminalSettings(),
            launchAtLogin: FakeLaunchAtLogin(),
            defaultViewer: FakeDefaultViewer(),
            hotKeys: FakeHotKeys(),
            search: FakeSearchSettings(),
            appearance: FakeAppearance(),
            fullDiskAccess: FakeFullDiskAccess(),
            updates: FakeUpdates())
    }

    final class FakeUpdates: UpdateControlling {
        var isAutomatic = true
        var problem: String?
        var buttonTitle = "지금 확인"
        var statusText = "지금 버전 0.3.0"
        var onChange: (() -> Void)?
        func checkNow() {}
    }

    final class FakeFullDiskAccess: FullDiskAccessControlling {
        var isGranted = false
        func openSystemSettings() { isGranted = true }
    }

    final class FakeAppearance: AppearanceSettingsControlling {
        var appearanceMode = AppearanceMode.system
        var material = ThemeMaterial.automatic
        var glass = GlassAppearance.standard
        var themeID = ThemeID.dachs
    }

    final class FakeTerminalSettings: TerminalSettingsControlling {
        var terminalBundleID = "com.googlecode.iterm2"
        var availableTerminals = [
            TerminalChoice(bundleID: "com.apple.Terminal", name: "터미널"),
            TerminalChoice(bundleID: "com.googlecode.iterm2", name: "iTerm2"),
            TerminalChoice(bundleID: "com.mitchellh.ghostty", name: "Ghostty"),
        ]
    }

    final class FakeLaunchAtLogin: LaunchAtLoginControlling {
        var status = LaunchAtLoginStatus.disabled
        var environmentProblem: String? = "앱 번들(Dachsniff.app)로 실행해야 합니다. 지금은 개발용 실행 파일입니다."
        func enable() throws { status = .enabled }
        func disable() throws { status = .disabled }
        func openSystemSettings() {}
    }

    final class FakeDefaultViewer: DefaultViewerControlling {
        var status = DefaultFileViewerStatus(
            ownBundleID: AppIdentity.bundleID, fileViewerBundleID: nil, folderHandlerBundleID: "com.apple.finder")
        func register() async throws {
            status.fileViewerBundleID = status.ownBundleID
            status.folderHandlerBundleID = status.ownBundleID
        }
        func restore() async throws {
            status.fileViewerBundleID = nil
            status.folderHandlerBundleID = "com.apple.finder"
        }
    }

    final class FakeHotKeys: HotKeySettingsControlling {
        var combinations: [HotKeyAction: KeyCombination] = [
            .quickSearch: KeyCombination(keyCode: 49, modifiers: .option),
        ]
        func combination(for action: HotKeyAction) -> KeyCombination? { combinations[action] }
        func assign(_ combination: KeyCombination?, to action: HotKeyAction) -> HotKeyAssignmentResult {
            combinations[action] = combination
            return .saved
        }
    }

    final class FakeSearchSettings: SearchSettingsControlling {
        var indexStatusText = "색인됨: 1,284,310개 · 3분 전 갱신"
        var onIndexStatusChange: (() -> Void)?
        var indexesExternalVolumes = true
        var indexesNetworkVolumes = false
        var indexedVolumesText: String? = "USB(색인 중 12,345개)"
        var excludedFolders = [
            URL(fileURLWithPath: "/Users/me/Library/Caches", isDirectory: true),
            URL(fileURLWithPath: "/Users/me/Projects/app/node_modules", isDirectory: true),
            URL(fileURLWithPath: "/Volumes/Backup", isDirectory: true),
        ]
        func addExcludedFolder(_ folder: URL) -> Bool {
            guard !excludedFolders.contains(folder) else { return false }
            excludedFolders.append(folder)
            return true
        }
        func removeExcludedFolder(_ folder: URL) { excludedFolders.removeAll { $0 == folder } }
        func rebuildIndex() {
            indexStatusText = "색인 중… 42%"
            onIndexStatusChange?()
        }
    }
}
