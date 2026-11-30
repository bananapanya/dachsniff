import AppKit
import FinderPlusCore

/// 파일 작업 실패를 알림으로 보여 준다. 창이 있으면 시트로, 없으면 앱 전체 알림으로 띄운다.
/// 알림이 떠 있는 동안 다른 실패가 오면 줄을 세워 하나씩 보여 준다(시트는 창마다 하나만 붙는다).
final class FileOperationErrorPresenter {
    private struct Pending {
        let summary: FileOperationFailureSummary
        weak var window: NSWindow?
    }

    private var pending: [Pending] = []
    private var isShowing = false

    func present(_ summary: FileOperationFailureSummary, in window: NSWindow?) {
        if DebugSnapshot.isActive {
            // 스냅샷 시나리오가 결과를 확인할 수 있게 표준 오류에도 적는다.
            let text = ([summary.title] + summary.details).joined(separator: " / ")
            FileHandle.standardError.write(Data("작업 오류: \(text)\n".utf8))
        }
        pending.append(Pending(summary: summary, window: window))
        showNext()
    }

    private func showNext() {
        guard !isShowing, !pending.isEmpty else { return }
        let next = pending.removeFirst()
        isShowing = true

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = next.summary.title
        alert.informativeText = next.summary.informativeText
        alert.addButton(withTitle: "확인")

        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] _ in
            self?.isShowing = false
            self?.showNext()
        }
        // 창에 이미 다른 시트(충돌 대화상자, 이름 확인 등)가 있으면 AppKit이 그 시트가 닫힌 뒤에 띄운다.
        if let window = next.window ?? NSApp.keyWindow ?? NSApp.mainWindow, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }
}
