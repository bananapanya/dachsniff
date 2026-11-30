import AppKit
import FinderPlusCore

/// 단축키를 눌러서 정하는 단추. 누르면 녹음 상태가 되고, 조합을 누르면 `onCommit`으로 알린다.
///
/// - Esc: 취소. ⌫: 단축키 지우기(`onCommit(nil)`).
/// - 쓸 수 없는 조합(⌘·⌥·⌃ 없음)은 받지 않고 잠깐 안내만 한다.
/// - `onCommit`이 false를 돌려주면(충돌, 이미 사용 중) 이전 값으로 되돌린다. 이유 표시는 호출한 쪽이 한다.
final class KeyRecorderView: NSButton {
    /// 조합을 정했을 때. 받아들였으면 true.
    var onCommit: ((KeyCombination?) -> Bool)?

    /// 지금 보여 주는 조합.
    var combination: KeyCombination? {
        didSet { refreshTitle() }
    }

    private(set) var isRecording = false {
        didSet { refreshTitle() }
    }

    private var hint: String? {
        didSet { refreshTitle() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(toggleRecording)
        refreshTitle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 160, height: super.intrinsicContentSize.height)
    }

    // MARK: - 녹음

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            hint = nil
            isRecording = true
            window?.makeFirstResponder(self)
        }
    }

    private func stopRecording() {
        isRecording = false
        hint = nil
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { return super.keyDown(with: event) }
        handle(event)
    }

    /// ⌘ 조합은 메뉴 단축키보다 먼저 여기서 받아야 한다.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return super.performKeyEquivalent(with: event) }
        handle(event)
        return true
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let modifiers = Self.modifiers(from: flags)
        if modifiers.isEmpty, event.keyCode == 53 {  // Esc
            stopRecording()
            return
        }
        if modifiers.isEmpty, event.keyCode == 51 || event.keyCode == 117 {  // ⌫, ⌦
            commit(nil)
            return
        }
        let candidate = KeyCombination(keyCode: UInt32(event.keyCode), modifiers: modifiers)
        guard candidate.isValidGlobalHotKey else {
            hint = "⌘, ⌥, ⌃ 중 하나와 함께 누르세요"
            return
        }
        commit(candidate)
    }

    private func commit(_ candidate: KeyCombination?) {
        let accepted = onCommit?(candidate) ?? true
        if accepted { combination = candidate }
        stopRecording()
    }

    static func modifiers(from flags: NSEvent.ModifierFlags) -> KeyCombination.Modifiers {
        var result: KeyCombination.Modifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        return result
    }

    private func refreshTitle() {
        if isRecording {
            title = hint ?? "키를 누르세요…"
        } else {
            title = combination?.displayString ?? "지정 안 함"
        }
    }
}
