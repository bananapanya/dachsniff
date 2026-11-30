import AppKit

/// 속성·태그 변경 실패를 사용자에게 알린다. 메시지는 이미 한국어로 된 `localizedDescription`을 쓴다.
enum ErrorPresenter {
    /// 창이 있으면 시트로, 없으면 앱 모달로 띄운다. 여러 개면 앞의 몇 개만 보여준다.
    static func present(_ errors: [Error], in window: NSWindow?) {
        guard !errors.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        if errors.count == 1 {
            alert.messageText = errors[0].localizedDescription
        } else {
            alert.messageText = "항목 \(errors.count)개를 변경하지 못했습니다."
            let shown = errors.prefix(5).map(\.localizedDescription)
            let more = errors.count > shown.count ? "\n외 \(errors.count - shown.count)개" : ""
            alert.informativeText = shown.joined(separator: "\n") + more
        }
        alert.addButton(withTitle: "확인")
        if let window, window.isVisible, window.attachedSheet == nil {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
