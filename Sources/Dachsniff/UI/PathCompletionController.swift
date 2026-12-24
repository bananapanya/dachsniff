import AppKit
import DachsniffCore
import os

/// 경로 입력 필드에 붙이는 자동완성("경로 자동완성"). 입력하는 동안 `PathCompleter` 후보를 필드 아래 목록으로
/// 보여 준다. 후보 계산은 백그라운드에서 하고 입력이 멈추면(디바운스) 한다. 상태 규칙은 `PathCompletionState`.
///
/// 필드의 delegate는 바꾸지 않는다. 필드의 기존 `NSTextFieldDelegate`(예: `PathBarController`)가 아래 세
/// 곳에서 이 컨트롤러를 부른다.
///
/// ```swift
/// func controlTextDidChange(_ notification: Notification) {
///     completion.textDidChange()
/// }
///
/// func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
///     if completion.handleCommand(commandSelector) { return true }   // 맨 앞에서
///     ... // 기존 처리: insertNewline → commit(), cancelOperation → finishEditing
/// }
///
/// func controlTextDidEndEditing(_ notification: Notification) {
///     completion.endEditing()
///     ...
/// }
/// ```
///
/// - Tab(`insertTab:`): 강조된 후보, 없으면 공통 접두사까지 채운다. 항상 소비한다.
/// - ↑/↓(`moveUp:`/`moveDown:`): 목록이 있으면 강조를 옮기고 소비한다.
/// - Return(`insertNewline:`): 강조된 후보가 있으면 필드에 넣고 목록을 닫는다. 소비하지 않으므로 기존 처리가
///   이어서 바뀐 필드 값으로 이동한다.
/// - Esc(`cancelOperation:`): 목록이 열려 있으면 닫기만 하고 소비한다. 닫혀 있으면 소비하지 않는다(기존 처리가
///   편집을 취소한다).
/// - 편집을 코드로 끝낼 때(이동 성공 후 필드를 숨기는 등)도 `endEditing()`을 부르면 목록이 확실히 닫힌다.
final class PathCompletionController: NSObject {
    let textField: NSTextField
    /// 목록을 이 뷰 아래에 맞춰 띄운다. 기본은 입력 필드. 경로 바 전체 너비에 맞추려면 바꾼다.
    weak var anchorView: NSView?

    private let completer: PathCompleter
    private let debouncer: Debouncer
    private let queue = DispatchQueue(label: "local.dachsniff.path-completion", qos: .userInitiated)
    /// 마지막 요청의 번호. 큐에서 기다리는 사이 새 글자가 들어온 요청은 폴더를 읽지 않고 버린다.
    private let latest = OSAllocatedUnfairLock(initialState: 0)
    private(set) var state = PathCompletionState()
    let popup = PathCompletionPopup()

    /// - Parameters:
    ///   - completer: 후보 계산기. 테스트·스냅샷은 가짜 lister를 넣는다.
    ///   - delay: 입력이 멈춘 뒤 계산까지 기다리는 시간.
    init(textField: NSTextField, completer: PathCompleter = PathCompleter(), delay: TimeInterval = 0.12) {
        self.textField = textField
        self.completer = completer
        self.debouncer = Debouncer(delay: delay)
        super.init()
        popup.onChoose = { [weak self] index in
            self?.choose(index)
        }
    }

    deinit {
        popup.hide()
    }

    // MARK: - delegate에서 부르는 곳

    /// `controlTextDidChange(_:)`에서 부른다.
    func textDidChange() {
        if let query = state.textDidChange(currentText) {
            schedule(query)
        } else {
            debouncer.cancel()
        }
        refreshPopup()
    }

    /// `control(_:textView:doCommandBy:)` 맨 앞에서 부른다. true면 키를 소비한 것이니 그대로 true를 돌려준다.
    func handleCommand(_ selector: Selector) -> Bool {
        guard let key = Self.key(for: selector) else { return false }
        let response = state.handle(key)
        perform(response)
        return response.handled
    }

    /// `controlTextDidEndEditing(_:)`에서, 또는 편집을 코드로 끝낼 때 부른다.
    func endEditing() {
        debouncer.cancel()
        latest.withLock { $0 += 1 }
        state.reset()
        popup.hide()
    }

    // MARK: - 동작

    private static func key(for selector: Selector) -> PathCompletionKey? {
        switch selector {
        case #selector(NSResponder.insertTab(_:)): return .tab
        case #selector(NSResponder.moveUp(_:)): return .up
        case #selector(NSResponder.moveDown(_:)): return .down
        case #selector(NSResponder.insertNewline(_:)): return .accept
        case #selector(NSResponder.cancelOperation(_:)): return .cancel
        default: return nil
        }
    }

    private func choose(_ index: Int) {
        perform(state.choose(index))
    }

    private func perform(_ response: PathCompletionResponse) {
        if let newText = response.newText {
            setText(newText)
        }
        if let query = response.query {
            schedule(query)
        }
        refreshPopup()
    }

    private func schedule(_ query: PathCompletionQuery) {
        guard query.immediate else {
            debouncer.schedule { [weak self] in
                self?.compute(query.text)
            }
            return
        }
        debouncer.cancel()
        compute(query.text)
    }

    private func compute(_ text: String) {
        let completer = self.completer, latest = self.latest
        let number = latest.withLock { $0 += 1; return $0 }
        queue.async { [weak self] in
            guard latest.withLock({ $0 }) == number else { return }
            let result = completer.completions(for: text, limit: 200)
            DispatchQueue.main.async {
                self?.receive(result, for: text)
            }
        }
    }

    private func receive(_ result: PathCompletion, for text: String) {
        if let response = state.receive(result, for: text) {
            perform(response)
        } else {
            refreshPopup()
        }
    }

    private func refreshPopup() {
        guard state.isOpen, textField.currentEditor() != nil else {
            popup.hide()
            return
        }
        popup.show(state.candidates, highlighted: state.highlightedIndex, below: anchorView ?? textField)
    }

    // MARK: - 필드 글자

    /// 편집 중이면 필드 편집기의 글자(아직 필드 값에 반영되지 않은 입력 포함).
    private var currentText: String {
        (textField.currentEditor() as? NSTextView)?.string ?? textField.stringValue
    }

    /// 글자를 바꾸고 커서를 끝에 둔다. `controlTextDidChange`가 다시 오지 않는다.
    private func setText(_ text: String) {
        if let editor = textField.currentEditor() as? NSTextView {
            editor.string = text
            editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            editor.scrollRangeToVisible(editor.selectedRange())
        } else {
            textField.stringValue = text
        }
    }
}
