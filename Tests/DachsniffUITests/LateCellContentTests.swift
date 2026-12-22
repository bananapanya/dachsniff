import AppKit
import QuickLookThumbnailing
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 칸을 만든 뒤에 도착하는 것: 썸네일과 장식(태그 점·iCloud 상태).
extension BrowsingUITests {
    private final class Renderer: ThumbnailRendering {
        private var waiting: [(request: QLThumbnailGenerator.Request, completion: (NSImage?) -> Void)] = []
        private(set) var started = 0
        private(set) var cancelled = 0

        func render(_ request: QLThumbnailGenerator.Request, completion: @escaping (NSImage?) -> Void) {
            started += 1
            waiting.append((request, completion))
        }

        func cancel(_ request: QLThumbnailGenerator.Request) {
            cancelled += 1
            waiting.removeAll { $0.request === request }
        }

        func finish() {
            let done = waiting
            waiting = []
            for entry in done { entry.completion(NSImage(size: NSSize(width: 64, height: 64))) }
        }
    }

    @Test func folderUpdateKeepsThumbnailsBeingMade() async {
        let renderer = Renderer()
        let icons = IconViewController(settings: ViewSettings(mode: .icon), thumbnails: ThumbnailCache(generator: renderer), interactions: nil)
        let window = window(icons)
        defer { window.close() }
        let photo = items(["a.jpg"])
        icons.show(photo, keepingState: false)
        icons.collectionView.layoutSubtreeIfNeeded()
        await wait { renderer.started == 1 }
        icons.show(photo + items(["b.txt"]), keepingState: true)
        await wait { renderer.started == 2 }
        #expect(renderer.started == 2 && renderer.cancelled == 0)
        renderer.finish()
        #expect(icons.thumbnails.image(for: photo[0], pointSize: icons.itemStyle.iconSize, scale: icons.backingScale).isFinal)
        #expect(icons.thumbnails.pendingCount == 0)
    }

    @Test func thumbnailNobodyWaitsForIsCancelled() async throws {
        let renderer = Renderer()
        let cache = ThumbnailCache(maxConcurrent: 1, generator: renderer)
        let files = items(["a.jpg", "b.jpg"])
        let first = try #require(cache.requestThumbnail(for: files[0], pointSize: 64, scale: 2) { _ in })
        let second = try #require(cache.requestThumbnail(for: files[1], pointSize: 64, scale: 2) { _ in })
        await wait { renderer.started == 1 }
        first.cancel()
        await wait { renderer.started == 2 }
        // 자리가 나서 기다리던 다음 것을 만든다.
        #expect(renderer.cancelled == 1 && renderer.started == 2)
        #expect(cache.pendingCount == 1)
        second.cancel()
        await wait { cache.pendingCount == 0 }
        #expect(renderer.cancelled == 2)
    }

    @Test(arguments: [ViewMode.list, .column]) func decorationsReachRowsPreparedOutsideTheView(_ mode: ViewMode) async throws {
        let files = items((100..<300).map { "\($0).txt" })
        var state = CloudState.notInCloud
        ItemDecorationController.cloudOverride = { _ in CloudSyncInfo(state: state) }
        defer { ItemDecorationController.cloudOverride = nil }
        let list = FileListViewController(settings: .standard, interactions: nil)
        let columns = ColumnViewController(loader: { _, _, _ in files })
        let view: NSViewController & PaneContentView = mode == .list ? list : columns
        let decorations = view.interactions.decorations
        decorations.onUpdate = view.refreshDecorations
        let window = window(view)
        defer { window.close() }
        let folder = URL(fileURLWithPath: "/tmp/dachsniff-ui", isDirectory: true)
        if mode == .list { list.show(files, keepingState: false) } else { columns.showPath(folder, root: folder) }
        await wait { view.itemCount == files.count }
        let table = try #require(mode == .list ? list.tableView : columns.tableViews.last)

        func madeRows() -> [(row: Int, cell: NSView?)] {
            var rows: [(row: Int, cell: NSView?)] = []
            table.enumerateAvailableRowViews { rows.append(($1, $0.view(atColumn: 0) as? NSView)) }
            return rows
        }
        func allRead(as expected: CloudState) -> Bool {
            madeRows().allSatisfy { decorations.cachedDecoration(for: files[$0.row].url)?.cloud.state == expected }
        }
        // 조금 내린다. 맨 위 행들은 화면을 벗어나도 만들어진 채로 남는다.
        table.scroll(NSPoint(x: 0, y: 60))
        window.layoutIfNeeded()
        await wait { allRead(as: .notInCloud) }
        #expect(allRead(as: .notInCloud))
        let visible = table.rows(in: table.visibleRect)
        #expect(madeRows().contains { !visible.contains($0.row) })

        state = .notDownloaded
        decorations.invalidate(files.map(\.url))
        await wait { allRead(as: .notDownloaded) }
        #expect(allRead(as: .notDownloaded))
        let bare = madeRows().filter { made in
            let stack = (made.cell as? FileNameCellView)?.decorationStack ?? (made.cell as? ColumnCellView)?.decorationStack
            return stack?.summary.isEmpty != false
        }
        #expect(bare.map(\.row).isEmpty)
    }
}
