import AppKit
import QuickLookThumbnailing
import DachsniffCore

extension DebugSystemScenario {
    /// 같은 런 루프에 지나간 항목을 모사한다. 실제 파일을 만들거나 속성을 읽기 전에 예약을 버린다.
    func checkScrollMemory() {
        let decorations = ItemDecorationController()
        for index in 0..<10_000 {
            _ = decorations.decoration(for: Self.root.appendingPathComponent("목록-\(index)", isDirectory: false))
        }
        let kept = decorations.retainedCount
        let waiting = decorations.waitingCount
        CachePressure.shared.observers.notify(true)
        let trimmed = decorations.retainedCount
        let ok = kept == 1024 && waiting <= 1280 && trimmed == 128 && decorations.waitingCount == 128
        decorations.reset()
        DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · 1만 행 뒤 장식 \(kept), 대기 \(waiting), 메모리 압력 뒤 \(trimmed)")
    }

    func checkTransfers() {
        var progress = FileOperationProgress()
        progress.totalBytes = 3_200_000_000
        progress.completedBytes = 1_200_000_000
        progress.totalItems = 80
        progress.completedItems = 26
        progress.currentItem = url("여행 사진.jpg")
        let models = [
            OperationRowModel(id: 1, title: "80개 항목 복사 중", state: .running, progress: progress,
                              remainingSeconds: 50, bytesPerSecond: 40_000_000, isTransfer: true),
            OperationRowModel(id: 2, title: "“프로젝트” 복사 중", state: .paused, progress: FileOperationProgress(),
                              isTransfer: true, hasStarted: false),
            OperationRowModel(id: 3, title: "“자료” 복사 중", state: .pending, progress: FileOperationProgress(),
                              isTransfer: true, hasStarted: false),
        ]
        let list = OperationProgressListView()
        list.apply(models)
        let frame = NSRect(x: 0, y: 0, width: OperationProgressListView.width, height: list.preferredHeight)
        let window = NSPanel(contentRect: frame, styleMask: [.titled, .utilityWindow], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = list
        window.center()
        window.orderFront(nil)
        capture("transfers", window: window)
        var actions = [String]()
        list.onPauseTransfers = { actions.append("정지") }
        list.onResumeTransfers = { actions.append("재개") }
        let buttons = list.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }
        for title in ["모두 일시 정지", "모두 재개"] { buttons.first { $0.title == title }?.performClick(nil) }
        list.apply([models[0]])
        let ok = actions == ["정지", "재개"] && list.preferredHeight == OperationRowView.height
        DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · 전송 모두 일시 정지·재개 단추와 한 행 복귀")
        window.close()
    }

    func checkThumbnails(_ done: @escaping () -> Void) {
        let renderer = SnapshotThumbnailRenderer()
        var now: TimeInterval = 100
        let cache = ThumbnailCache(costLimit: 100_000, maxConcurrent: 1, generator: renderer, uptime: { now })
        let file = FileItem(url: url("보고서.txt"), name: "보고서.txt", isDirectory: false, size: 40)
        let other = FileItem(url: url("메모.md"), name: "메모.md", isDirectory: false, size: 10)
        let image = NSImage(size: NSSize(width: 128, height: 128))
        var received = 0
        let first = cache.requestThumbnail(for: file, pointSize: 128, scale: 1) { _ in received += 10 }
        let second = cache.requestThumbnail(for: file, pointSize: 64, scale: 1) { _ in received += 1 }
        first?.cancel()
        let third = cache.requestThumbnail(for: other, pointSize: 64, scale: 1) { _ in received += 100 }
        let discarded = cache.requestThumbnail(for: other, pointSize: 512, scale: 1) { _ in received += 1000 }
        discarded?.cancel()
        DispatchQueue.main.async {
            let limited = renderer.renders == 1 && cache.pendingCount == 2
            renderer.finish(image)
            let hit = cache.image(for: file, pointSize: 32, scale: 1)
            let reused = hit.isFinal && hit.image === image && received == 1 && cache.cachedBytes <= 100_000
            DispatchQueue.main.async {
                let started = renderer.renders == 2
                renderer.finish(nil)
                let failed = cache.requestThumbnail(for: other, pointSize: 64, scale: 1) { _ in }
                now += 31
                let retry = cache.requestThumbnail(for: other, pointSize: 64, scale: 1) { _ in received += 100 }
                DispatchQueue.main.async {
                    retry?.cancel()
                    // 만들던 썸네일은 다시 거는 칸이 없는지 보고 다음 차례에 취소한다.
                    DispatchQueue.main.async {
                        renderer.finish(image)
                        let cancelled = renderer.cancelled == 1 && received == 1 && cache.pendingCount == 0
                        let retryable = failed == nil && retry != nil && renderer.renders == 3
                        CachePressure.shared.observers.notify(true)
                        let ok = limited && reused && started && retryable && cancelled && cache.cachedBytes == 0
                        DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · 썸네일 동시 생성 제한, 축소 재사용, 취소, 실패 재시도, 메모리 회수")
                        withExtendedLifetime((second, third)) { done() }
                    }
                }
            }
        }
    }
}

/// 생성 순서와 실패, 취소 직후의 늦은 응답을 실제 Quick Look 없이 재현한다.
private final class SnapshotThumbnailRenderer: ThumbnailRendering {
    private var callbacks: [(NSImage?) -> Void] = []
    private(set) var renders = 0
    private(set) var cancelled = 0

    func render(_ request: QLThumbnailGenerator.Request, completion: @escaping (NSImage?) -> Void) {
        renders += 1
        callbacks.append(completion)
    }

    func cancel(_ request: QLThumbnailGenerator.Request) { cancelled += 1 }

    func finish(_ image: NSImage?) {
        if !callbacks.isEmpty { callbacks.removeFirst()(image) }
    }
}
