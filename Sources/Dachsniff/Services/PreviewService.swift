import AppKit
import Quartz

/// Quick Look 패널의 표시와 데이터 공급.
final class PreviewService: NSObject {
    /// 미리 볼 대상. 패널이 요청할 때마다 호출된다.
    var urlsProvider: () -> [URL] = { [] }
    /// 패널이 떠 있는 동안의 키 입력. 처리했으면 true.
    var keyHandler: ((NSEvent) -> Bool)?

    func toggle() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func attach(to panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    func detach(from panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    /// 선택이 바뀌었을 때 떠 있는 패널의 내용을 갱신한다.
    func refresh() {
        Self.visiblePanel?.reloadData()
    }

    /// 응답자 체인의 화면이 바뀌었을 때 떠 있는 패널이 새 화면을 따라가게 한다.
    static func updatePanelController() {
        visiblePanel?.updateController()
    }

    private static var visiblePanel: QLPreviewPanel? {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible else { return nil }
        return panel
    }
}

extension PreviewService: QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urlsProvider().count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let urls = urlsProvider()
        guard urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }
}

extension PreviewService: QLPreviewPanelDelegate {
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        return keyHandler?(event) ?? false
    }
}
