import AppKit
import DachsniffCore

/// "서버에 연결…"(⌘K) 대화상자를 띄운다. 앱에서 하나를 만들어 두고 메뉴 액션에서 `show(attachedTo:)`를 부른다.
///
/// ```swift
/// let panel = ConnectToServerPanelController(recents: RecentServersStore(fileURL: AppStorage.fileURL("recent-servers.json")))
/// panel.onMounted = { [weak self] volumeURL in self?.activeBrowser?.navigate(to: volumeURL) }
/// // 메뉴 액션(⌘K): panel.show(attachedTo: NSApp.keyWindow)
/// ```
@MainActor
final class ConnectToServerPanelController: NSObject, NSWindowDelegate {
    /// 볼륨이 마운트되면 불린다(이미 마운트돼 있던 경우 포함). 탐색 화면이 이 URL로 이동하면 된다.
    var onMounted: ((URL) -> Void)?

    private let recents: RecentServersStore
    private let connector: ServerConnector
    private var window: NSWindow?
    private weak var parent: NSWindow?

    var isShown: Bool { window != nil }

    init(recents: RecentServersStore, connector: ServerConnector? = nil) {
        self.recents = recents
        self.connector = connector ?? ServerConnector()
        super.init()
    }

    /// `parent`가 있으면 그 창의 시트로, 없으면 화면 가운데 독립 창으로 띄운다. 이미 떠 있으면 앞으로 가져온다.
    func show(attachedTo parent: NSWindow?, address: String? = nil) {
        if let window {
            if self.parent == nil { window.makeKeyAndOrderFront(nil) }
            return
        }
        let controller = ConnectToServerViewController(recents: recents, connector: connector)
        if let address { controller.addressField.stringValue = address }
        controller.onMounted = { [weak self] url in self?.onMounted?(url) }
        controller.onFinish = { [weak self] in self?.dismiss() }

        let window = NSWindow(contentViewController: controller)
        window.title = "서버에 연결"
        window.styleMask = parent == nil ? [.titled, .closable] : [.titled]
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.window = window
        self.parent = parent

        if let parent {
            parent.beginSheet(window)
        } else {
            window.center()
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func dismiss() {
        guard let window else { return }
        self.window = nil
        if let parent, parent.attachedSheet === window {
            parent.endSheet(window)
        }
        window.orderOut(nil)
        parent = nil
    }

    /// 독립 창의 닫기 단추. 기다리던 연결은 그만둔다.
    func windowWillClose(_ notification: Notification) {
        connector.cancel()
        window = nil
        parent = nil
    }
}
