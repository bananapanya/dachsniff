import AppKit
import DachsniffCore

/// 다른 앱으로 넘기는 동작(기본 앱으로 열기, 터미널, Finder).
struct ExternalLauncher {
    func open(_ url: URL) {
        if NSWorkspace.shared.open(url) { BrowserLibrary.shared.remember(url, as: .files) }
    }

    /// 지정한 폴더에서 터미널을 연다. 터미널 앱을 찾지 못하면 false.
    func openTerminal(at directory: URL, bundleID: String) -> Bool {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return false
        }
        NSWorkspace.shared.open([directory], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    func revealInFinder(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// `activateFileViewerSelecting`은 전역 `NSFileViewer`의 앱으로 간다. Dachsniff가 기본 파일 뷰어면 자신에게 돌아오므로,
    /// 이 프로세스에서만 Finder로 덮어쓴다. AppKit은 이 값을 한 번만 읽으니 앱을 켤 때 부른다. 전역 설정은 그대로다.
    static func keepFinderAsViewer() {
        let defaults = UserDefaults.standard
        var overrides = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        overrides[SystemFileViewerPreferences.fileViewerKey as String] = DefaultFileViewerManager.finderBundleID
        defaults.setVolatileDomain(overrides, forName: UserDefaults.argumentDomain)
    }
}
