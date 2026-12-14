import AppKit
import DachsniffCore

/// "단축키" 탭: 동작마다 전역 단축키를 정한다.
final class HotKeySettingsViewController: NSViewController {
    private let hotKeys: HotKeySettingsControlling
    private var recorders: [HotKeyAction: KeyRecorderView] = [:]
    private var messageLabels: [HotKeyAction: NSTextField] = [:]

    init(hotKeys: HotKeySettingsControlling) {
        self.hotKeys = hotKeys
        super.init(nibName: nil, bundle: nil)
        title = "단축키"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        let rows = HotKeyAction.allCases.map { row(for: $0) }
        let intro = SettingsUI.note("다른 앱에서도 사용할 수 있는 단축키입니다. 입력란을 클릭한 뒤 키 조합을 누르세요.")
        let footer = SettingsUI.note("⌫ 키로 단축키를 지우고 Esc 키로 입력을 취소합니다.")

        let stack = NSStackView(views: [SettingsUI.heading("전역 단축키"), intro, SettingsUI.section(rows), footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        view = SettingsUI.container(stack, width: 520)
        preferredContentSize = view.fittingSize
    }

    private func row(for action: HotKeyAction) -> NSView {
        let label = NSTextField(labelWithString: action.title)

        let recorder = KeyRecorderView()
        recorder.setAccessibilityLabel("\(action.title) 단축키")
        recorder.combination = hotKeys.combination(for: action)
        recorder.onCommit = { [weak self] combination in self?.commit(combination, for: action) ?? false }
        recorders[action] = recorder

        let clear = NSButton(title: "지우기", target: self, action: #selector(clear(_:)))
        clear.setAccessibilityLabel("\(action.title) 단축키 지우기")
        clear.bezelStyle = .rounded
        clear.identifier = NSUserInterfaceItemIdentifier(action.rawValue)

        let message = SettingsUI.note("")
        message.textColor = .systemRed
        message.isHidden = true
        messageLabels[action] = message

        let line = SettingsUI.row(label, trailing: NSStackView(views: [recorder, clear]))
        let column = NSStackView(views: [line, message])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        message.preferredMaxLayoutWidth = 380
        return column
    }

    private func commit(_ combination: KeyCombination?, for action: HotKeyAction) -> Bool {
        let result = hotKeys.assign(combination, to: action)
        switch result {
        case .saved: show(nil, for: action)
        case .invalid: show("⌘, ⌥, ⌃ 중 하나와 함께 누르세요.", for: action)
        case .conflict(let other): show("‘\(other.title)’에 지정된 단축키입니다.", for: action)
        case .unavailable(let reason): show(reason, for: action)
        }
        return result == .saved
    }

    private func show(_ text: String?, for action: HotKeyAction) {
        guard let label = messageLabels[action] else { return }
        label.stringValue = text ?? ""
        label.isHidden = text == nil
    }

    @objc private func clear(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let action = HotKeyAction(rawValue: raw),
              let recorder = recorders[action] else { return }
        if commit(nil, for: action) { recorder.combination = nil }
    }
}
