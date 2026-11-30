import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: BrowserWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenuBuilder().build()

        let startURL = DebugSnapshot.startURL ?? FileManager.default.homeDirectoryForCurrentUser
        let controller = BrowserWindowController(startURL: startURL)
        windowController = controller

        if let snapshotURL = DebugSnapshot.outputURL, let window = controller.window {
            // 스냅샷 모드: 앱을 앞으로 가져오지 않고 찍은 뒤 종료한다.
            window.orderBack(nil)
            DebugSnapshot.schedule(for: window, to: snapshotURL)
            return
        }

        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
