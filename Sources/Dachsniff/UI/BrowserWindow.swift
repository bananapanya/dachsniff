import AppKit

/// 탐색 창. 활성 칸을 따라가기 위해 클릭·포커스 변화를 창 컨트롤러에 알리고,
/// 포커스가 칸 밖(사이드바 등)에 있어도 탐색 메뉴가 활성 칸에 가도록 액션을 넘긴다.
final class BrowserWindow: NSWindow {
    /// 마우스 단추를 누르기 직전(창 좌표). 누른 칸을 활성으로 만드는 데 쓴다.
    var onMouseDown: ((NSPoint) -> Void)?
    /// 마우스 단추를 누른 처리가 끝난 뒤. 포커스가 활성 칸 밖에 남았으면 옮기는 데 쓴다.
    var onMouseDownHandled: ((NSPoint) -> Void)?
    /// 첫 응답자가 바뀐 뒤.
    var onFirstResponderChange: ((NSResponder?) -> Void)?
    /// 응답자 체인에서 처리하지 못한 액션을 받을 대상(활성 칸의 탐색 화면).
    var fallbackActionTarget: (() -> NSResponder?)?
    /// ⌃Tab / ⌃⇧Tab. 키 처리 순서와 상관없이 탭 전환이 되도록 창에서 먼저 받는다.
    var onControlTab: ((_ backwards: Bool) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.charactersIgnoringModifiers == "/",
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           let browser = fallbackActionTarget?() as? BrowserViewController, browser.isFocusInContent,
           !browser.isEditingText, !browser.isShowingSearchResults, !browser.interactions.isRenaming {
            browser.filterCurrentFolder(nil)
            return
        }
        let isMouseDown = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        if isMouseDown { onMouseDown?(event.locationInWindow) }
        super.sendEvent(event)
        if isMouseDown { onMouseDownHandled?(event.locationInWindow) }
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let changed = super.makeFirstResponder(responder)
        if changed { onFirstResponderChange?(firstResponder) }
        return changed
    }

    /// 창은 원래 `undo:`/`redo:`를 자기 실행 취소 관리자(글자 편집용)로 받는다. 글자를 편집하는 중이 아니면
    /// 받지 않아서, 포커스가 사이드바에 있어도 ⌘Z가 활성 칸의 파일 실행 취소로 가게 한다(`supplementalTarget`).
    /// 손쉬운 사용(VoiceOver, 창 관리 앱 등)은 NULL 셀렉터로 물을 수 있어서 강제로 풀지 않는다.
    override func responds(to aSelector: Selector!) -> Bool {
        if let aSelector, Self.fileUndoActions.contains(aSelector), !(firstResponder is NSText) {
            return false
        }
        return super.responds(to: aSelector)
    }

    private static let fileUndoActions: Set<Selector> = [#selector(BrowserViewController.undo(_:)), #selector(BrowserViewController.redo(_:))]

    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let target = fallbackActionTarget?(), target.responds(to: action) {
            return target
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let tabKeyCode: UInt16 = 48
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == tabKeyCode, modifiers == .control || modifiers == [.control, .shift], let onControlTab {
            onControlTab(modifiers.contains(.shift))
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
