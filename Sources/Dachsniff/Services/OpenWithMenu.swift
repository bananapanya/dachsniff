import AppKit
import DachsniffCore
import UniformTypeIdentifiers

/// "다음으로 열기" 하위 메뉴. 기본 앱(기본), 나머지 앱, 구분선, "기타…" 순서.
/// 앱 목록은 메뉴가 열릴 때(`menuNeedsUpdate`) 처음 한 번 조회한다. 컨텍스트 메뉴를 만들 때마다 조회하지 않는다.
///
/// 쓰는 법: `OpenWithMenu.menuItem(for: selectedURLs, window: view.window)`로 만든 항목을 메뉴에 넣는다.
/// 항목이 메뉴를 들고 있으므로 따로 보관할 필요가 없다. 선택이 바뀌면 새로 만든다.
@MainActor
final class OpenWithMenu: NSMenu, NSMenuDelegate {
    private let urls: [URL]
    private weak var window: NSWindow?
    private let lookup: OpenWithLookup
    private let onError: (Error) -> Void
    private var populated = false

    /// - Parameters:
    ///   - window: "기타…" 선택 창을 시트로 띄울 창. nil이면 독립 창.
    ///   - onError: 앱을 열지 못했을 때. 기본은 경고창.
    init(urls: [URL], window: NSWindow? = nil, lookup: OpenWithLookup = OpenWithLookup(), onError: ((Error) -> Void)? = nil) {
        self.urls = urls
        self.window = window
        self.lookup = lookup
        self.onError = onError ?? Self.showAlert
        super.init(title: "다음으로 열기")
        autoenablesItems = false
        delegate = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:)는 쓰지 않는다")
    }

    /// 상위 메뉴에 넣을 "다음으로 열기" 항목. 선택이 비어 있으면 비활성.
    static func menuItem(
        for urls: [URL],
        window: NSWindow? = nil,
        lookup: OpenWithLookup = OpenWithLookup(),
        onError: ((Error) -> Void)? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: "다음으로 열기", action: nil, keyEquivalent: "")
        item.submenu = OpenWithMenu(urls: urls, window: window, lookup: lookup, onError: onError)
        item.isEnabled = !urls.isEmpty
        return item
    }

    // MARK: - 채우기

    func menuNeedsUpdate(_ menu: NSMenu) {
        populate()
    }

    /// 항목을 채운다. 메뉴가 열릴 때 자동으로 불리며, 한 번만 채운다.
    func populate() {
        guard !populated else { return }
        populated = true
        removeAllItems()

        let entries = lookup.entries(for: urls)
        for entry in entries {
            let item = actionItem(title: entry.title) { [weak self] in self?.open(with: entry.app.url) }
            item.setAlwaysVisibleImage(lookup.icon(for: entry.app))
            addItem(item)
        }
        if entries.isEmpty {
            let none = NSMenuItem(title: "열 수 있는 응용 프로그램 없음", action: nil, keyEquivalent: "")
            none.isEnabled = false
            addItem(none)
        }
        addItem(.separator())
        addItem(actionItem(title: "기타…") { [weak self] in self?.chooseOtherApp() })
    }

    // MARK: - 열기

    private func open(with appURL: URL) {
        let onError = onError
        let urls = self.urls
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            DispatchQueue.main.async {
                if let error { onError(error) }
                else { for url in urls { BrowserLibrary.shared.remember(url, as: .files) } }
            }
        }
    }

    private func chooseOtherApp() {
        let panel = NSOpenPanel()
        panel.title = "다음으로 열기"
        panel.message = "선택한 항목을 열 응용 프로그램을 고르세요."
        panel.prompt = "열기"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        // 고르는 동안 메뉴가 다시 만들어질 수 있어 이 메뉴를 붙잡아 둔다.
        let handle: (NSApplication.ModalResponse) -> Void = { [self] response in
            guard response == .OK, let appURL = panel.url else { return }
            open(with: appURL)
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: handle)
        } else {
            panel.begin(completionHandler: handle)
        }
    }

    // MARK: - 항목 만들기

    private func actionItem(title: String, handler: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        MenuItemClosureTarget.attach(to: item, handler: handler)
        return item
    }

    private static func showAlert(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = "항목을 열 수 없습니다."
        alert.runModal()
    }
}
