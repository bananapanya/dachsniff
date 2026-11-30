import AppKit

/// 정보 가져오기 창을 띄우고 관리한다. 메뉴·단축키(⌘I, ⌃⌘I)에서 이것만 부르면 된다.
///
/// - `show(for:)`: 항목마다 창 하나. 같은 항목의 창이 이미 있으면 새로 만들지 않고 앞으로 가져온다.
/// - `showSummary(for:)`: 여러 항목을 한 창에 요약한다. 같은 항목 묶음이면 기존 창을 쓴다.
///
/// 창에서 잠금·숨김·확장자·설명·권한·iCloud를 바꾸면 `attributesDidChangeNotification`을,
/// 태그를 바꾸면 `TagCenter.didChangeNotification`을 보낸다(userInfo `changedURLsKey`: `[URL]`).
final class InfoWindowPresenter {
    static let attributesDidChangeNotification = Notification.Name("local.finderplus.InfoWindow.attributesDidChange")
    /// userInfo 키. 값은 바뀐 `[URL]`. `TagCenter.changedURLsKey`와 같다.
    static let changedURLsKey = TagCenter.changedURLsKey

    static let shared = InfoWindowPresenter()

    /// 한 번에 이보다 많은 항목을 고르면 창을 여러 개 띄우는 대신 요약 창 하나로 보여준다.
    var maximumSeparateWindows = 10

    private var windows: [URL: InfoWindowController] = [:]
    private var summaries: [InfoSummaryWindowController] = []
    private var cascadePoint: NSPoint?

    /// 항목마다 정보 창을 띄운다. 너무 많으면 요약 창으로 대신한다.
    func show(for urls: [URL]) {
        let unique = Self.unique(urls)
        guard !unique.isEmpty else { return }
        guard unique.count <= maximumSeparateWindows else {
            showSummary(for: unique)
            return
        }
        for url in unique {
            if let existing = windows[url] {
                existing.showWindow(nil)
                continue
            }
            let controller = InfoWindowController(url: url)
            controller.onClose = { [weak self] _ in self?.windows[url] = nil }
            windows[url] = controller
            present(controller)
        }
    }

    /// 여러 항목을 요약한 창 하나를 띄운다. 항목이 하나면 일반 정보 창을 띄운다.
    func showSummary(for urls: [URL]) {
        let unique = Self.unique(urls)
        guard unique.count > 1 else {
            show(for: unique)
            return
        }
        if let existing = summaries.first(where: { Set($0.urls) == Set(unique) }) {
            existing.showWindow(nil)
            return
        }
        let controller = InfoSummaryWindowController(urls: unique)
        controller.onClose = { [weak self] closed in self?.summaries.removeAll { $0 === closed } }
        summaries.append(controller)
        present(controller)
    }

    /// 열린 정보 창을 모두 닫는다.
    func closeAll() {
        (Array(windows.values) as [InfoWindowBase] + summaries).forEach { $0.close() }
    }

    // MARK: - 배치

    /// 새 창은 앞 창에서 계단식으로 비켜 놓는다. 첫 창(또는 화면 아래까지 내려간 경우)은 화면 오른쪽 위쪽에 둔다.
    private func present(_ controller: InfoWindowBase) {
        guard let window = controller.window else { return }
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let start = NSPoint(x: visible.maxX - window.frame.width - 260, y: visible.maxY - 40)
        var point = windows.count + summaries.count == 1 ? start : (cascadePoint ?? start)
        if !visible.contains(point) || point.y - 300 < visible.minY || point.x + window.frame.width > visible.maxX {
            point = start
        }
        window.setFrameTopLeftPoint(point)
        cascadePoint = NSPoint(x: point.x + Self.cascadeOffset, y: point.y - Self.cascadeOffset)
        controller.showWindow(nil)
    }

    private static let cascadeOffset: CGFloat = 22

    private static func unique(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        return urls.map(\.standardizedFileURL).filter { seen.insert($0).inserted }
    }
}
