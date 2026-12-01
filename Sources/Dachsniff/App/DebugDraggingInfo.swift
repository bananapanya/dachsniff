import AppKit

/// 스냅샷 시나리오용 가짜 끌기 정보. 마우스 없이 목록·탭·사이드바의 놓기 처리(검사와 받기)를 그대로 부른다.
/// 끌어온 파일은 이 프로세스만의 이름 붙인 클립보드에 올린다(사용자의 끌기 클립보드를 건드리지 않게).
final class DebugDraggingInfo: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    var draggingLocation: NSPoint
    let draggingSourceOperationMask: NSDragOperation
    private weak var source: AnyObject?
    private weak var window: NSWindow?

    /// - Parameters:
    ///   - location: 창 좌표.
    ///   - mask: 끌어온 쪽이 허락한 동작. ⌥를 누르면 시스템이 `.copy`만 남긴다.
    ///   - source: 끌기를 시작한 객체(이 앱의 목록이면 그 표, 다른 앱이면 nil).
    init(urls: [URL], location: NSPoint, mask: NSDragOperation, source: AnyObject?, window: NSWindow?) {
        draggingPasteboard = Self.pasteboard()
        draggingPasteboard.writeObjects(urls.map { $0 as NSURL })
        draggingLocation = location
        draggingSourceOperationMask = mask
        self.source = source
        self.window = window
        super.init()
    }

    /// 탭 끌기. 실제 끌기처럼 클립보드에는 탭 형식(탭 id)만 올린다. `source`는 끌기 시작한 탭 뷰다.
    init(tabID: UUID, location: NSPoint, source: TabItemView?, window: NSWindow?) {
        draggingPasteboard = Self.pasteboard()
        draggingPasteboard.setString(tabID.uuidString, forType: TabItemView.dragType)
        draggingLocation = location
        draggingSourceOperationMask = .move
        self.source = source
        self.window = window
        super.init()
    }

    private static func pasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: pasteboardName)
        pasteboard.clearContents()
        return pasteboard
    }

    private static var pasteboardName: NSPasteboard.Name {
        NSPasteboard.Name("local.dachsniff.snapshot-drag.\(ProcessInfo.processInfo.processIdentifier)")
    }

    /// 끌기 클립보드를 놓아 준다(종료할 때).
    static func releasePasteboard() {
        NSPasteboard(name: pasteboardName).releaseGlobally()
    }

    var draggingDestinationWindow: NSWindow? { window }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}

    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions = [],
        for view: NSView?,
        classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}
