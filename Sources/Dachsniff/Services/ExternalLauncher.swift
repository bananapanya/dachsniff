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
}
