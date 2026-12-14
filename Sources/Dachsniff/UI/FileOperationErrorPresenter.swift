import AppKit
import DachsniffCore

/// 파일 작업 실패를 알림으로 보여 준다. 창이 있으면 시트로, 없으면 앱 전체 알림으로 띄운다.
/// 알림이 떠 있는 동안 다른 실패가 오면 줄을 세워 하나씩 보여 준다(시트는 창마다 하나만 붙는다).
final class FileOperationErrorPresenter {
    private struct Pending {
        let summary: FileOperationFailureSummary
        weak var window: NSWindow?
        let failures: [FileOperationError]
        let retry: (() -> Void)?
    }

    private var pending: [Pending] = []
    private var isShowing = false

    func present(
        _ summary: FileOperationFailureSummary, failures: [FileOperationError],
        in window: NSWindow?, retry: (() -> Void)?
    ) {
        if DebugSnapshot.isActive {
            // 스냅샷 시나리오가 결과를 확인할 수 있게 표준 오류에도 적는다.
            let text = ([summary.title] + summary.details).joined(separator: " / ")
            FileHandle.standardError.write(Data("작업 오류: \(text)\n".utf8))
        }
        pending.append(Pending(summary: summary, window: window, failures: failures, retry: retry))
        showNext()
    }

    /// 같은 이름도 위치가 다르면 따로 표시한다. 전체 목록을 선택해서 복사할 수 있다.
    private static func details(for failures: [FileOperationError]) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 440, height: min(240, CGFloat(failures.count) * 65))
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.isSelectable = true
            text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            text.textContainerInset = NSSize(width: 4, height: 6)
            text.string = failures.map { "\($0.url.path)\n\($0.message)" }.joined(separator: "\n\n")
            text.setAccessibilityLabel("전체 오류 내역")
        }
        return scroll
    }

    private func showNext() {
        guard !isShowing, !pending.isEmpty else { return }
        let next = pending.removeFirst()
        isShowing = true

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = next.summary.title
        if next.failures.count == 1 {
            alert.informativeText = next.failures.first?.url.path ?? ""
        } else {
            alert.accessoryView = Self.details(for: next.failures)
        }
        alert.addButton(withTitle: "확인")
        if next.retry != nil { alert.addButton(withTitle: "실패한 항목 다시 시도") }

        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            self?.isShowing = false
            if response == .alertSecondButtonReturn { next.retry?() }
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
