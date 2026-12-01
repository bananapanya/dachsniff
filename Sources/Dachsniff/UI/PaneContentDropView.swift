import AppKit
import DachsniffCore

/// 칸의 내용 영역(탭 막대 아래). 선택된 탭의 탐색 화면을 담고, 탭을 끌어 오면 놓을 자리를 보여 주고 받는다.
///
/// 가장자리(`PaneDropZone`)에 놓으면 그쪽에 새 칸, 가운데에 놓으면 이 칸으로 옮긴다. 실제 변경은 창이 한다.
/// 탭 형식만 등록한다. AppKit은 끌기 클립보드의 형식을 등록한 가장 안쪽 뷰에 보내므로,
/// 파일 끌기는 지금처럼 안쪽 목록·아이콘·컬럼 화면이 받고 이 뷰에는 오지 않는다.
final class PaneContentDropView: NSView {
    /// 이 자리에 이 탭을 놓을 수 있는지. false면 표시도 하지 않는다.
    var canDropTab: ((_ tabID: UUID, _ zone: PaneDropZone) -> Bool)?
    /// 놓았을 때. 받았으면 true.
    var onDropTab: ((_ tabID: UUID, _ zone: PaneDropZone) -> Bool)?

    let overlay = PaneDropOverlayView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(overlay)
        registerForDraggedTypes([TabItemView.dragType])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:)는 지원하지 않습니다.")
    }

    override var isFlipped: Bool { true }

    /// 탐색 화면을 넣는다. 놓을 자리 표시는 늘 그 위에 둔다.
    func addContent(_ view: NSView) {
        addSubview(view, positioned: .below, relativeTo: overlay)
    }

    /// 창 좌표의 점이 가리키는 자리.
    func zone(atWindowPoint point: NSPoint) -> PaneDropZone {
        let local = convert(point, from: nil)
        return PaneDropZone.zone(
            x: Double(local.x), y: Double(local.y), width: Double(bounds.width), height: Double(bounds.height)
        )
    }

    // MARK: - NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDrop(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDrop(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        overlay.hide()
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        overlay.hide()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        overlay.hide()
        guard let (tabID, zone) = acceptableDrop(sender) else { return false }
        return onDropTab?(tabID, zone) ?? false
    }

    private func updateDrop(_ info: NSDraggingInfo) -> NSDragOperation {
        guard let (_, zone) = acceptableDrop(info) else {
            overlay.hide()
            return []
        }
        let rect = zone.highlight(width: Double(bounds.width), height: Double(bounds.height))
        overlay.show(NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height))
        return .move
    }

    private func acceptableDrop(_ info: NSDraggingInfo) -> (UUID, PaneDropZone)? {
        guard let tabID = TabItemView.draggedTabID(info) else { return nil }
        let zone = zone(atWindowPoint: info.draggingLocation)
        return canDropTab?(tabID, zone) == true ? (tabID, zone) : nil
    }
}
