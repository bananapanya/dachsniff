import AppKit
import DachsniffCore

/// 파일 작업 큐의 진행률 창(`작업 진행 상황`). 큐를 스스로 관찰하고, 오래 걸리는 작업이 있을 때만 떠오른다.
///
/// - 작업이 0.5초 넘게 이어지면 자동으로 나타나고, 큐가 비면 잠시 뒤 숨는다(시간 판단은 `ProgressWindowVisibility`).
/// - 보조 패널이라 키 창이 되지 않는다. 브라우저의 키 포커스를 빼앗지 않는다.
/// - `showWindow()`로 띄우면(메뉴 항목) 사용자가 닫을 때까지 남는다. 작업이 없으면 빈 안내가 보인다.
/// - 사용자가 창을 닫으면 지금 이어지는 작업 동안은 다시 띄우지 않는다.
final class OperationProgressWindowController: NSObject, NSWindowDelegate {
    private let queue: FileOperationQueue
    private let panel: NSPanel
    private let listView = OperationProgressListView()
    private var observation: Observation?

    private var estimators: [FileOperationID: RemainingTimeEstimator] = [:]
    private var visibility = ProgressWindowVisibility()
    private var isPinned = false
    private var visibilityTimer: DispatchWorkItem?
    private var hasBeenPlaced = false

    init(queue: FileOperationQueue) {
        self.queue = queue
        panel = Self.makePanel(content: listView)
        super.init()
        panel.delegate = self
        listView.onPauseTransfers = { [weak self] in self?.queue.pauseTransfers() }
        listView.onResumeTransfers = { [weak self] in self?.queue.resumeTransfers() }
        listView.onCancel = { [weak self] id in
            guard let id = id.base as? FileOperationID else { return }
            self?.queue.cancel(id)
        }
        listView.onTogglePause = { [weak self] id, wasPaused in
            guard let id = id.base as? FileOperationID else { return }
            if wasPaused { self?.queue.resume(id) } else { self?.queue.pause(id) }
        }
        observation = queue.observe { [weak self] snapshots in
            // 큐의 콜백 큐가 메인이 아닐 수도 있다.
            DispatchQueue.main.async { self?.update(snapshots) }
        }
        update(queue.snapshots)
    }

    deinit {
        visibilityTimer?.cancel()
        observation?.cancel()
        panel.delegate = nil
        panel.close()
    }

    /// "작업 진행 상황" 메뉴 항목용. 창을 앞으로 띄운다(키 창이 되지는 않는다).
    func showWindow() {
        isPinned = true
        applyVisibility()
    }

    // MARK: - 큐 관찰

    private func update(_ snapshots: [FileOperationSnapshot]) {
        let now = Date()
        var current: [FileOperationID: RemainingTimeEstimator] = [:]
        let rows = snapshots.map { snapshot -> OperationRowModel in
            var estimator = estimators[snapshot.id] ?? RemainingTimeEstimator()
            estimator.record(snapshot.progress, state: snapshot.state, at: now)
            current[snapshot.id] = estimator
            let remaining = snapshot.state == .running ? estimator.remaining(for: snapshot.progress) : nil
            return OperationRowModel(snapshot: snapshot, remainingSeconds: remaining, bytesPerSecond: estimator.bytesPerSecond)
        }
        estimators = current
        apply(rows: rows)
        visibility.update(isBusy: !snapshots.isEmpty, now: now)
        applyVisibility()
        scheduleVisibilityCheck()
    }

    /// 행을 그리고 창 크기를 맞춘다. 큐 없이 만든 모델로 화면을 확인할 때도 쓴다.
    func apply(rows: [OperationRowModel]) {
        listView.apply(rows)
        resizeToFit()
    }

    // MARK: - 보이기·숨기기

    /// 새 알림이 없어도 "0.5초 지남", "비고 1초 지남"에 맞춰 다시 판단한다.
    private func scheduleVisibilityCheck() {
        visibilityTimer?.cancel()
        visibilityTimer = nil
        guard let delay = visibility.nextEvaluation(now: Date()) else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.visibility.update(isBusy: self.visibility.isBusy, now: Date())
            self.applyVisibility()
            self.scheduleVisibilityCheck()
        }
        visibilityTimer = item
        // 경계에서 한 박자 빨리 깨어나 다시 기다리지 않게 조금 더 기다린다.
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.01, execute: item)
    }

    private func applyVisibility() {
        if isPinned || visibility.isVisible {
            guard !panel.isVisible else { return }
            resizeToFit()
            if !hasBeenPlaced { place() }
            panel.orderFrontRegardless()
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func windowWillClose(_ notification: Notification) {
        isPinned = false
        visibility.dismiss()
        scheduleVisibilityCheck()
    }

    // MARK: - 창

    private static func makePanel(content: NSView) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: OperationProgressListView.width, height: 64),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.title = "작업 진행 상황"
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // 제목 줄도 본문과 같은 바탕으로 보이게 한다.
        panel.titlebarAppearsTransparent = true
        panel.backgroundColor = Theme.surface
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.contentView = content
        return panel
    }

    /// 위쪽 모서리를 고정한 채 행 수에 맞게 높이를 바꾼다.
    private func resizeToFit() {
        let content = NSSize(width: OperationProgressListView.width, height: listView.preferredHeight)
        let newFrame = panel.frameRect(forContentRect: NSRect(origin: .zero, size: content))
        var frame = panel.frame
        guard abs(frame.height - newFrame.height) > 0.5 || abs(frame.width - newFrame.width) > 0.5 else { return }
        frame.origin.y += frame.height - newFrame.height
        frame.size = newFrame.size
        panel.setFrame(frame, display: panel.isVisible)
    }

    /// 처음 뜰 때만: 기본 창 위쪽 가운데 근처. 그 뒤로는 사용자가 옮긴 자리를 지킨다.
    private func place() {
        hasBeenPlaced = true
        let anchor = NSApp.mainWindow?.frame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        var frame = panel.frame
        frame.origin.x = (anchor.midX - frame.width / 2).rounded()
        frame.origin.y = (anchor.maxY - 90 - frame.height).rounded()
        panel.setFrame(frame, display: false)
    }
}
