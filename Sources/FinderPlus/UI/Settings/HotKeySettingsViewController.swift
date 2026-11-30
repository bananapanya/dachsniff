import AppKit
import FinderPlusCore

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
        let intro = SettingsUI.note("어느 앱에서든 누르면 FinderPlus가 반응합니다. 칸을 누른 뒤 원하는 키 조합을 누르세요. ⌫는 지우기, Esc는 취소입니다.")
        let footer = SettingsUI.note("다른 앱이나 시스템이 이미 쓰는 조합은 등록되지 않습니다.")

        let stack = NSStackView(views: [intro] + rows + [footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        view = SettingsUI.container(stack, width: 520)
        preferredContentSize = view.fittingSize
    }

    private func row(for action: HotKeyAction) -> NSView {
        let label = NSTextField(labelWithString: action.title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 120).isActive = true

        let recorder = KeyRecorderView()
        recorder.combination = hotKeys.combination(for: action)
        recorder.onCommit = { [weak self] combination in self?.commit(combination, for: action) ?? false }
        recorders[action] = recorder

        let clear = NSButton(title: "지우기", target: self, action: #selector(clear(_:)))
        clear.bezelStyle = .rounded
        clear.identifier = NSUserInterfaceItemIdentifier(action.rawValue)

        let message = SettingsUI.note("")
        message.textColor = .systemRed
        message.isHidden = true
        messageLabels[action] = message

        let line = NSStackView(views: [label, recorder, clear])
        line.spacing = 10
        line.alignment = .firstBaseline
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
        case .invalid: show("쓸 수 없는 조합입니다.", for: action)
        case .conflict(let other): show("\(other.title)에서 이미 쓰고 있습니다.", for: action)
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
