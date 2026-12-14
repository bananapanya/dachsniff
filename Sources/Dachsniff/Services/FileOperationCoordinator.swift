import AppKit
import DachsniffCore

/// 앱 전체의 파일 작업 창구. 작업 큐 하나와 실행 취소 목록 하나를 모든 창·탭이 같이 쓴다
/// (⌘Z가 어느 창에서 한 작업이든 되돌리고, 진행률 창이 모든 작업을 보여 주게).
///
/// 하는 일:
/// - 작업을 큐에 넣는다. 충돌은 `conflictPresenter`에 묻는다.
/// - 작업이 끝나면(실패·취소 포함) 바뀐 폴더를 `observeChangedFolders` 구독자에게 알린다.
///   열린 탭들이 그 폴더를 보고 있으면 다시 읽는다(실시간 갱신은 5단계).
/// - 실패한 항목이 있으면 엔진의 한국어 메시지로 요약해 알린다. 실패를 조용히 버리지 않는다.
///
/// 메인 스레드에서만 쓴다. 큐의 콜백도 메인 스레드로 온다.
final class FileOperationCoordinator {
    /// 연결 지점 2 — 진행률: 진행률 창은 이 큐를 직접 관찰한다
    /// (`queue.observe`로 진행 중인 작업, `cancel`/`pause`/`resume`으로 조작). 여기서 따로 할 일은 없다.
    let queue: FileOperationQueue
    let pasteboard: PasteboardService

    /// 연결 지점 1 — 충돌: 대상에 같은 이름이 있을 때 사용자에게 묻는 곳.
    ///
    /// - 인자: 충돌 정보, 작업을 시작한 창(시트를 붙일 곳, 없으면 nil), 답을 줄 `reply`.
    /// - 메인 스레드에서 불린다. `reply`는 정확히 한 번, 아무 스레드에서나 부른다.
    ///   답을 기다리는 동안 그 작업만 멈춰 있다(큐의 다른 작업과 UI는 계속 돈다).
    /// - nil이면 엔진의 기본 정책(`FileOperationOptions.defaultConflictAction`, 둘 다 유지)을 쓴다.
    ///   작업을 큐에 넣을 때 값을 본다: 그 뒤에 연결하면 다음 작업부터 적용된다.
    var conflictPresenter: ((FileConflict, NSWindow?, @escaping (ConflictResolution) -> Void) -> Void)?

    private let errorPresenter = FileOperationErrorPresenter()
    private let folderObservers = ObserverList<Set<String>>()
    private var completionObservation: Observation?

    init(queue: FileOperationQueue = FileOperationQueue(), pasteboard: PasteboardService) {
        self.queue = queue
        self.pasteboard = pasteboard
        completionObservation = queue.observeCompletions { [weak self] result in
            TrashCatalog(defaults: AppStorage.defaults).record(result.record)
            self?.operationDidFinish(result)
        }
    }

    // MARK: - 작업

    /// 작업을 큐에 넣는다. `window`는 충돌·오류 시트를 붙일 창이다.
    /// `completion`은 끝나면 한 번 불린다(실패 알림 전, 목록 다시 읽기 알림 전).
    @discardableResult
    func perform(
        _ operation: FileOperation,
        window: NSWindow?,
        cut: Int? = nil,
        retry: FileOperationRetry? = nil,
        completion: ((FileOperationResult) -> Void)? = nil
    ) -> FileOperationID {
        var options = options(for: window)
        options.retry = retry
        return queue.add(operation, options: options) { [weak self, weak window] result in
            guard let self else { return }
            if let cut { self.pasteboard.finishPaste(changeCount: cut, result: result) }
            completion?(result)
            guard let summary = result.failureSummary else { return }
            guard let plan = result.retry else {
                self.errorPresenter.present(summary, failures: result.failures, in: window, retry: nil)
                return
            }
            self.errorPresenter.present(summary, failures: result.failures, in: window) { [weak self, weak window] in
                guard let self else { return }
                if let cut, !self.pasteboard.beginRetry(changeCount: cut) {
                    NSSound.beep()
                    return
                }
                self.perform(plan.operation, window: window, cut: cut, retry: plan, completion: completion)
            }
        }
    }

    // MARK: - 실행 취소

    var canUndo: Bool { queue.undoStack.canUndo }
    var canRedo: Bool { queue.undoStack.canRedo }
    /// 편집 메뉴 제목. 예: "이동 실행 취소".
    var undoMenuTitle: String { queue.undoStack.undoMenuTitle }
    var redoMenuTitle: String { queue.undoStack.redoMenuTitle }

    /// 마지막 작업을 되돌린다. 되돌릴 것이 없으면 false.
    @discardableResult
    func undo(window: NSWindow?, completion: ((FileOperationResult) -> Void)? = nil) -> Bool {
        revert(redo: false, window: window, completion: completion)
    }

    @discardableResult
    func redo(window: NSWindow?, completion: ((FileOperationResult) -> Void)? = nil) -> Bool {
        revert(redo: true, window: window, completion: completion)
    }

    // MARK: - 바뀐 폴더 알림

    /// 작업이 끝날 때마다 내용이 바뀌었을 수 있는 폴더의 키(`folderKey`)를 받는다. 반환값을 들고 있는 동안만 불린다.
    func observeChangedFolders(_ handler: @escaping (Set<String>) -> Void) -> Observation {
        folderObservers.add(handler)
    }

    /// 폴더 비교용 키. 심볼릭 링크(`/tmp` → `/private/tmp`)와 끝의 "/"를 정리한다.
    static func folderKey(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    // MARK: - 내부

    private func options(for window: NSWindow?) -> FileOperationOptions {
        var options = FileOperationOptions()
        options.confirmation = { [weak window] warning, reply in
            ConflictDialogPresenter.confirm(warning, in: window, reply: reply)
        }
        if let presenter = conflictPresenter {
            options.conflictResolver = { [weak window] conflict, reply in
                presenter(conflict, window, reply)
            }
        }
        return options
    }

    private func operationDidFinish(_ result: FileOperationResult) {
        let keys = Set(result.affectedFolders.map(Self.folderKey))
        guard !keys.isEmpty else { return }
        folderObservers.notify(keys)
    }

    @discardableResult
    private func revert(redo: Bool, window: NSWindow?, completion: ((FileOperationResult) -> Void)?) -> Bool {
        let finished: (FileOperationResult) -> Void = { [weak self, weak window] result in
            completion?(result)
            guard let self, let summary = result.failureSummary else { return }
            let retry = { [weak self, weak window] in
                guard let self else { return }
                guard result.canRetryRevert(on: self.queue.undoStack, redo: redo) else {
                    let alert = NSAlert()
                    alert.messageText = "작업 기록이 바뀌었습니다."
                    alert.informativeText = "편집 메뉴에서 되돌릴 작업을 다시 확인해 주세요."
                    alert.runModal()
                    return
                }
                self.revert(redo: redo, window: window, completion: completion)
            }
            let available = result.canRetryRevert(on: self.queue.undoStack, redo: redo)
            self.errorPresenter.present(summary, failures: result.failures, in: window, retry: available ? retry : nil)
        }
        let options = options(for: window)
        return (redo ? queue.redo(options: options, completion: finished) : queue.undo(options: options, completion: finished)) != nil
    }
}
