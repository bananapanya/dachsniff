import AppKit
import DachsniffCore

/// "태그…" 편집 화면을 띄운다. 기준 뷰가 있으면 팝오버로, 없으면(메뉴에서 연 경우) 마우스 근처의 작은 패널로.
/// 한 번에 하나만 열린다.
final class TagEditorPresenter: NSObject, NSWindowDelegate {
    static let shared = TagEditorPresenter()

    private var popover: NSPopover?
    private var panel: NSPanel?

    /// - Parameters:
    ///   - urls: 태그를 바꿀 항목.
    ///   - view, rect: 팝오버를 붙일 뷰와 그 안의 사각형(nil이면 뷰 전체).
    func show(for urls: [URL], relativeTo view: NSView? = nil, rect: NSRect? = nil, center: TagCenter? = nil) {
        guard !urls.isEmpty else { return }
        let center = center ?? .shared
        close()
        let controller = TagEditorViewController(urls: urls, center: center)
        if let view, view.window != nil {
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = controller
            popover.show(relativeTo: rect ?? view.bounds, of: view, preferredEdge: .maxY)
            self.popover = popover
        } else {
            showPanel(controller, title: Self.title(for: urls))
        }
    }

    func close() {
        popover?.close()
        popover = nil
        panel?.close()
        panel = nil
    }

    private func showPanel(_ controller: NSViewController, title: String) {
        let panel = makePanel(controller, title: title)

        // 메뉴를 누른 자리(마우스) 근처에 띄우되 화면 밖으로 나가지 않게 한다.
        let mouse = NSEvent.mouseLocation
        var frame = panel.frame
        frame.origin = NSPoint(x: mouse.x - 20, y: mouse.y - frame.height + 10)
        if let visible = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - frame.height)
        }
        panel.setFrame(frame, display: false)
        panel.makeKeyAndOrderFront(nil)
    }

    func makePanel(_ controller: NSViewController, title: String) -> NSPanel {
        let panel = TagPanel(
            contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: true)
        panel.title = title
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentViewController = controller
        panel.setContentSize(controller.view.fittingSize)
        self.panel = panel
        return panel
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSPanel, closing === panel else { return }
        // Return 없이 닫아도 입력하던 태그를 확정한다.
        closing.makeFirstResponder(nil)
        panel = nil
    }

    private static func title(for urls: [URL]) -> String {
        urls.count == 1 ? "태그 – \(MetadataLookup.names.value(forPath: urls[0].path) { urls[0].lastPathComponent })" : "태그 – 항목 \(urls.count)개"
    }
}

/// Esc로 닫으면 입력하던 태그를 버린다. 닫기 단추로 닫으면 `windowWillClose`가 확정한다.
private final class TagPanel: NSPanel {
    override func cancelOperation(_ sender: Any?) {
        if let editor = firstResponder as? NSTextView, editor.isFieldEditor {
            (editor.delegate as? NSControl)?.abortEditing()
        }
        close()
    }
}
