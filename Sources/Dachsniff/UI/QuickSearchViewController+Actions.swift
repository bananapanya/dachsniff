import AppKit
import Quartz
import DachsniffCore

// MARK: - 키 입력
//
// 입력은 검색 필드에 머문다. ↑/↓·Page Up/Down은 필드에서 결과 선택을 옮기고, Return은 열고, ⌘Return은
// 탐색 화면에서 보여 준다. Space는 필드에서는 글자이므로 표에 포커스가 있을 때만 Quick Look이고, ⌘Y는 어디서든 된다.

extension QuickSearchViewController {
    /// 검색 필드의 편집 명령.
    func handleFieldCommand(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)):
            results.moveSelection(by: -1)
        case #selector(NSResponder.moveDown(_:)):
            results.moveSelection(by: 1)
        case #selector(NSResponder.pageUp(_:)), #selector(NSResponder.scrollPageUp(_:)):
            results.moveSelection(by: -results.visibleRowCount)
        case #selector(NSResponder.pageDown(_:)), #selector(NSResponder.scrollPageDown(_:)):
            results.moveSelection(by: results.visibleRowCount)
        case #selector(NSResponder.insertNewline(_:)):
            let reveals = NSApp.currentEvent?.modifierFlags.contains(.command) == true
            afterCurrentSearch { reveals ? $0.revealSelection() : $0.openSelection() }
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
        default:
            return false
        }
        return true
    }

    /// 창 전체의 단축키(필드에 포커스가 있어도 받는다).
    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers == .command else { return false }
        if event.keyCode == 36 || event.keyCode == 76 {
            afterCurrentSearch { $0.revealSelection() }
            return true
        }
        // 한글 입력 중에는 `charactersIgnoringModifiers`가 "ㅈ"이고, `characters`는 메뉴 단축키처럼 "w"다.
        switch event.characters?.lowercased() {
        case "y":
            toggleQuickLook()
            return true
        case "c":
            // 필드에서 글자를 골랐으면 그 글자를 복사하게 둔다.
            if let editor = field.currentEditor(), view.window?.firstResponder === editor, editor.selectedRange.length > 0 {
                return false
            }
            return copySelectedPaths()
        case "w":
            onClose?()
            return true
        default:
            return false
        }
    }

    /// 표에 포커스가 있을 때의 키.
    func handleTableKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if isReturn, modifiers.isEmpty {
            openSelection()
            return true
        }
        if event.keyCode == 49, modifiers.isEmpty {
            toggleQuickLook()
            return true
        }
        if event.keyCode == 53 {
            onClose?()
            return true
        }
        // 글자를 치면 검색 필드로 돌아가 이어서 입력한다.
        guard modifiers.isSubset(of: [.shift]), let characters = event.characters, !characters.isEmpty,
              characters.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value < 0xF700 && $0.value != 0x7F })
        else { return false }
        view.window?.makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.moveToEndOfDocument(nil)
            // 글자가 아니라 키를 넘겨야 입력기가 한글을 조합한다(ㅎㅏㄴ이 아니라 한).
            editor.keyDown(with: event)
        }
        return true
    }

    /// Quick Look 패널이 떠 있을 때의 키. ↑/↓로 결과를 옮겨 가며 본다.
    func handlePreviewKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 126:
            results.moveSelection(by: -1)
            return true
        case 125:
            results.moveSelection(by: 1)
            return true
        default:
            return false
        }
    }

    // MARK: - 동작

    /// 기본 앱으로 연다. 폴더(패키지 제외)는 탐색 화면에서 연다. 연 뒤 창을 닫는다.
    func openSelection() {
        let hits = results.selectedHits
        guard !hits.isEmpty else { return }
        for hit in hits {
            if hit.isDirectory, !NSWorkspace.shared.isFilePackage(atPath: hit.path) {
                if let onOpenFolder {
                    onOpenFolder(hit.url)
                } else {
                    reveal(hit.url)
                }
            } else {
                ExternalLauncher().open(hit.url)
            }
        }
        onClose?()
    }

    /// 선택한 첫 항목을 탐색 화면에서 보여 준다(상위 폴더를 열고 선택). 그 뒤 창을 닫는다.
    func revealSelection() {
        guard let hit = results.selectedHit else { return }
        reveal(hit.url)
        onClose?()
    }

    private func reveal(_ url: URL) {
        if let onReveal {
            onReveal(url)
        } else {
            ExternalLauncher().revealInFinder([url])
        }
    }

    func toggleQuickLook() {
        guard !results.selectedHits.isEmpty || QLPreviewPanel.sharedPreviewPanelExists() else { return }
        previewService.toggle()
    }

    /// 고른 항목의 경로를 줄마다 하나씩 복사한다. 고른 것이 없으면 false.
    @discardableResult
    func copySelectedPaths() -> Bool {
        let paths = results.selectedHits.map(\.path)
        guard !paths.isEmpty else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
        return true
    }

    /// 떠 있는 Quick Look 패널을 닫는다(창을 닫을 때).
    func closeQuickLook() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible else { return }
        panel.orderOut(nil)
    }
}
