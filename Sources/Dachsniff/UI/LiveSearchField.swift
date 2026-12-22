import AppKit

/// 조합 중인 한글까지 바로 알리는 검색 입력란. 입력한 글자가 바뀔 때마다 액션을 보낸다.
///
/// 기본 검색 입력란은 확정된 글자만 알린다. 한글은 다음 글자를 칠 때까지 마지막 글자가 조합 중이라, 낱말을 다 쳐도
/// 조용하다. 편집기의 선택은 조합 중에도 글자를 따라 바뀌므로 그때 글자를 견줘 알린다.
final class LiveSearchField: NSSearchField {
    private var selectionObservation: NotificationObservation?
    private var sentText = ""

    override init(frame: NSRect) {
        super.init(frame: frame)
        sendsSearchStringImmediately = true
        selectionObservation = NotificationObservation(name: NSTextView.didChangeSelectionNotification, object: nil) { [weak self] in
            self?.sendTextIfChanged()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 코드로 넣은 글자는 알리지 않는다.
    override var stringValue: String {
        get { super.stringValue }
        set {
            sentText = newValue
            super.stringValue = newValue
        }
    }

    private func sendTextIfChanged() {
        guard let text = currentEditor()?.string, text != sentText else { return }
        sentText = text
        sendAction(action, to: target)
    }
}
