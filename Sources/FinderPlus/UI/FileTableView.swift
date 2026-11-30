import AppKit

/// 목록에서 직접 처리하는 키 입력.
enum FileListKeyCommand {
    case open      // Return, Enter
    case preview   // Space
    case back      // Delete(Backspace)

    init?(event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty else { return nil }

        switch event.keyCode {
        case 36, 76: self = .open
        case 49: self = .preview
        case 51: self = .back
        default: return nil
        }
    }
}

final class FileTableView: NSTableView {
    /// 처리했으면 true. false면 기본 동작으로 넘긴다.
    var onKeyCommand: ((FileListKeyCommand) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if let command = FileListKeyCommand(event: event), onKeyCommand?(command) == true {
            return
        }
        super.keyDown(with: event)
    }
}
