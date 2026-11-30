import AppKit

final class BrowserWindowController: NSWindowController {
    convenience init(startURL: URL) {
        let size = NSSize(width: 1000, height: 640)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        self.init(window: window)

        let browser = BrowserViewController(startURL: startURL)
        browser.onNavigate = { [weak window] url in
            window?.title = FileManager.default.displayName(atPath: url.path)
            window?.representedURL = url
        }

        window.contentViewController = browser
        window.setContentSize(size)
        window.minSize = NSSize(width: 480, height: 300)
        window.center()
        window.setFrameAutosaveName("FinderPlusMainWindow")
    }
}
