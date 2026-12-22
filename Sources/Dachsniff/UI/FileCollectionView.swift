import AppKit
import DachsniffCore

/// 아이콘·갤러리 보기의 컬렉션 뷰. 키 입력, 더블클릭, 우클릭 대상, 확대 제스처를 컨트롤러에 넘긴다.
final class FileCollectionView: NSCollectionView {
    /// Return·Space·Delete. 처리했으면 true.
    var onKeyCommand: ((FileListKeyCommand) -> Bool)?
    /// 화살표(⇧를 누르면 `extending`). 처리했으면 true.
    var onArrow: ((_ direction: GridDirection, _ extending: Bool) -> Bool)?
    /// 수식 키 없이 친 글자(type-select). 처리했으면 true.
    var onTypeSelect: ((String) -> Bool)?
    var onDoubleClick: ((_ indexPath: IndexPath, _ commandHeld: Bool) -> Void)?
    /// 트랙패드 확대/축소. nil이면 기본 동작.
    var onMagnify: ((NSEvent) -> Void)?
    /// 포커스나 창의 key 상태가 바뀌어 선택 강조색을 다시 그려야 할 때.
    var onEmphasisChange: (() -> Void)?
    /// 문맥 메뉴가 열리고(대상 항목, 빈 곳이면 nil) 닫힐 때(nil).
    var onMenuTargetChange: ((FileItem?) -> Void)?
    /// 화면 배율이 바뀌었을 때(다른 모니터로 옮김). 썸네일을 다시 고른다.
    var onBackingScaleChange: (() -> Void)?

    let menuTarget = ContextMenuTarget()
    /// 그 점의 항목(뷰 좌표). 화면 밖의 항목도 찾아야 한다: 키보드로 연 메뉴(⌃Return)는 고른 항목의 자리에서 열린다.
    var itemAtPoint: ((NSPoint) -> FileItem?)?

    private var windowObservers: [NSObjectProtocol] = []

    /// 선택을 강조색(파랑)으로 그릴지. 창이 key이고 이 뷰가 포커스를 가졌을 때만.
    var isEmphasized: Bool {
        guard let window else { return false }
        return window.isKeyWindow && window.firstResponder === self
    }

    override var acceptsFirstResponder: Bool { true }

    deinit {
        windowObservers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - 키보드

    override func keyDown(with event: NSEvent) {
        if let command = FileListKeyCommand(event: event), onKeyCommand?(command) == true {
            return
        }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control])
        if modifiers.isEmpty, let direction = Self.direction(for: event.keyCode) {
            if onArrow?(direction, event.modifierFlags.contains(.shift)) == true { return }
        } else if modifiers.isEmpty, let text = event.characters, Self.isTypeSelectText(text) {
            if onTypeSelect?(text) == true { return }
        }
        super.keyDown(with: event)
    }

    private static func direction(for keyCode: UInt16) -> GridDirection? {
        switch keyCode {
        case 123: return .left
        case 124: return .right
        case 125: return .down
        case 126: return .up
        default: return nil
        }
    }

    /// 제어 문자와 기능 키(U+F700–U+F8FF)는 type-select에 넣지 않는다.
    private static func isTypeSelectText(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
        }
    }

    // MARK: - 마우스

    override func mouseDown(with event: NSEvent) {
        let clicked = indexPath(at: event)
        super.mouseDown(with: event)
        if event.clickCount == 2, let clicked {
            onDoubleClick?(clicked, event.modifierFlags.contains(.command))
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        let item = itemAtPoint?(convert(event.locationInWindow, from: nil))
        // 빈 곳의 메뉴는 지금 폴더에 한다. Finder처럼 선택을 풀어 골라 둔 항목이 대상이 되지 않게 한다.
        if menu != nil, item == nil { deselectAll(nil) }
        menuTarget.begin(menu == nil ? nil : item)
        return menu
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        menuTarget.menuWillOpen()
        onMenuTargetChange?(menuTarget.item)
    }

    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
        super.didCloseMenu(menu, with: event)
        onMenuTargetChange?(nil)
        menuTarget.menuDidClose()
    }

    override func magnify(with event: NSEvent) {
        if let onMagnify {
            onMagnify(event)
        } else {
            super.magnify(with: event)
        }
    }

    private func indexPath(at event: NSEvent) -> IndexPath? {
        indexPathForItem(at: convert(event.locationInWindow, from: nil))
    }

    // MARK: - 포커스와 창 상태

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        onEmphasisChange?()
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        onEmphasisChange?()
        return resigned
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        guard let newWindow else { return }
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            windowObservers.append(center.addObserver(forName: name, object: newWindow, queue: .main) { [weak self] _ in
                self?.onEmphasisChange?()
            })
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        onBackingScaleChange?()
    }
}
