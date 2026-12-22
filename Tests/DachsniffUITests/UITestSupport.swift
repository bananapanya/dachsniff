import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 화면 동작 테스트. 포커스와 메인 스레드를 나눠 쓰므로 하나씩 돌린다. 창은 만들기만 하고 띄우지 않는다.
@MainActor @Suite(.serialized) struct BrowsingUITests {
    init() {
        // 앱의 상태 파일과 설정을 읽기 전에 스냅샷 모드로 바꿔 사용자의 것을 건드리지 않는다.
        setenv("DACHSNIFF_SNAPSHOT", NSTemporaryDirectory() + "dachsniff-ui-tests.png", 1)
        precondition(DebugSnapshot.isActive)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    func items(_ names: [String]) -> [FileItem] {
        names.map { FileItem(url: URL(fileURLWithPath: "/tmp/dachsniff-ui/\($0)", isDirectory: false), name: $0, isDirectory: false) }
    }

    func temporaryFolder(_ names: [String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("dachsniff-ui-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names { try Data(name.utf8).write(to: folder.appendingPathComponent(name)) }
        return folder
    }

    func window(_ controller: NSViewController) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        window.setContentSize(NSSize(width: 900, height: 600))
        window.layoutIfNeeded()
        return window
    }

    func browser(_ folder: URL) async -> (BrowserViewController, NSWindow) {
        let controller = BrowserViewController(startURL: folder)
        controller.fileOperations = FileOperationCoordinator(pasteboard: PasteboardService(pasteboard: DebugSnapshot.pasteboard))
        let window = window(controller)
        await wait { controller.shownFolder != nil }
        return (controller, window)
    }

    func rightClick(_ view: NSView, _ point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(
            with: .rightMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window?.windowNumber ?? 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    /// 표의 한 행에서 문맥 메뉴를 연 상태로 만든다.
    func openMenu(on table: ContextMenuTableView, row: Int) {
        table.menu = table.menu ?? NSMenu()
        let event = rightClick(table, NSPoint(x: 60, y: table.rect(ofRow: row).midY))
        if let menu = table.menu(for: event) { table.willOpenMenu(menu, with: event) }
    }

    func key(_ text: String, code: UInt16, in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
    }

    func hits(_ count: Int) -> [SearchHit] {
        (0..<count).map {
            SearchHit(id: .init($0), name: "f\($0)", path: "/tmp/f\($0)", isDirectory: false, isSymlink: false, isHidden: false,
                      size: 0, modificationDate: Date(), match: .prefix)
        }
    }

    func wait(_ seconds: Double = 3, until done: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
