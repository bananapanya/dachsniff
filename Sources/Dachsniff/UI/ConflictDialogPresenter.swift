import AppKit
import DachsniffCore

/// 파일 작업의 이름 충돌을 사용자에게 묻는다(`충돌 처리`).
///
/// 큐의 충돌 해결자에 이렇게 꽂는다:
/// `{ conflict, reply in ConflictDialogPresenter.shared.present(conflict, in: window, completion: reply) }`
///
/// - 아무 스레드에서나 부를 수 있다. 화면 일은 메인 스레드로 넘긴다.
/// - `completion`은 요청마다 정확히 한 번 불린다(메인 스레드).
/// - 창이 있으면 그 창의 시트로, 없거나 시트를 달 수 없는 상태면 앱 모달 알림으로 묻는다.
/// - 질문이 열려 있는 동안 온 충돌은 줄을 서서 하나씩 차례로 묻는다.
final class ConflictDialogPresenter {
    static let shared = ConflictDialogPresenter()

    private struct Request {
        let model: ConflictPromptModel
        weak var window: NSWindow?
        let completion: (ConflictResolution) -> Void
    }

    /// 메인 스레드에서만 만진다.
    private var pending: [Request] = []
    private var isPresenting = false

    // MARK: - 묻기

    func present(
        _ conflict: FileConflict,
        in window: NSWindow?,
        completion: @escaping (ConflictResolution) -> Void
    ) {
        present(ConflictPromptModel(conflict), in: window, completion: completion)
    }

    /// 평범한 값으로 묻는다. 실제 파일 없이 화면을 확인할 때도 쓴다.
    func present(
        _ model: ConflictPromptModel,
        in window: NSWindow?,
        completion: @escaping (ConflictResolution) -> Void
    ) {
        let request = Request(model: model, window: window, completion: completion)
        if Thread.isMainThread {
            enqueue(request)
        } else {
            DispatchQueue.main.async { [self] in enqueue(request) }
        }
    }

    private func enqueue(_ request: Request) {
        pending.append(request)
        pumpIfIdle()
    }

    private func pumpIfIdle() {
        guard !isPresenting, !pending.isEmpty else { return }
        let request = pending.removeFirst()
        isPresenting = true
        show(request) { [self] resolution in
            isPresenting = false
            request.completion(resolution)
            // 연속된 앱 모달 질문이 호출 스택을 쌓지 않게 한 번 끊는다.
            DispatchQueue.main.async { [self] in pumpIfIdle() }
        }
    }

    private func show(_ request: Request, finish: @escaping (ConflictResolution) -> Void) {
        let (alert, actions) = Self.makeAlert(for: request.model)
        var finished = false
        let complete: (NSApplication.ModalResponse) -> Void = { response in
            guard !finished else { return }
            finished = true
            finish(Self.resolution(for: response, alert: alert, actions: actions))
        }

        if let window = request.window, window.isVisible, !window.isMiniaturized, window.attachedSheet == nil {
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
            alert.beginSheetModal(for: window, completionHandler: complete)
        } else {
            Self.activateApp()
            complete(alert.runModal())
        }
    }

    private static func activateApp() {
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// 대치에 "모두 적용"을 골랐어도 영구 삭제는 항목마다 별도로 확인한다.
    static func confirm(_ warning: FileOperationWarning, in window: NSWindow?, reply: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = warning.title
        alert.informativeText = warning.details
        let stop = alert.addButton(withTitle: "중단")
        stop.keyEquivalent = "\r"
        switch warning {
        case .deletionWithoutTrash:
            alert.alertStyle = .critical
            stop.title = "취소"
            alert.addButton(withTitle: "영구 삭제").hasDestructiveAction = true
        case .permanentDeletion, .permanentReplacement:
            alert.alertStyle = .critical
            alert.addButton(withTitle: "영구 삭제하고 대치").hasDestructiveAction = true
        case .insufficientSpace:
            alert.alertStyle = .warning
            alert.addButton(withTitle: "그래도 계속")
        }
        let answer: (NSApplication.ModalResponse) -> Void = { reply($0 == .alertSecondButtonReturn) }
        if let window = window ?? NSApp.mainWindow, window.isVisible, !window.isMiniaturized, window.attachedSheet == nil {
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
            alert.beginSheetModal(for: window, completionHandler: answer)
        } else {
            activateApp()
            answer(alert.runModal())
        }
    }

    // MARK: - 알림 구성

    /// 모델에서 알림과, 버튼 순서대로의 동작 목록을 만든다.
    static func makeAlert(for model: ConflictPromptModel) -> (NSAlert, actions: [ConflictAction]) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = model.message
        alert.informativeText = model.informativeText
        alert.accessoryView = ConflictComparisonView(model: model)

        let actions = model.availableActions
        for action in actions {
            let button = alert.addButton(withTitle: ConflictPromptModel.buttonTitle(for: action))
            // 첫 버튼(둘 다 유지)이 기본이고, Esc는 중단이다.
            if action == .stop { button.keyEquivalent = "\u{1b}" }
        }

        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = ConflictPromptModel.applyToAllTitle
        return (alert, actions)
    }

    /// 눌린 버튼과 체크 상태를 답으로 바꾼다. 알 수 없는 응답(창이 강제로 닫힘 등)은 "중단"이다.
    static func resolution(
        for response: NSApplication.ModalResponse, alert: NSAlert, actions: [ConflictAction]
    ) -> ConflictResolution {
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        guard actions.indices.contains(index) else { return ConflictResolution(.stop) }
        let action = actions[index]
        let applyToAll = alert.suppressionButton?.state == .on
        // 중단에는 "나머지에 적용"이 의미가 없다.
        return ConflictResolution(action, applyToAll: action == .stop ? false : applyToAll)
    }
}
