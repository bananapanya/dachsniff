import AppKit

/// 메뉴 항목 클릭을 클로저로 바꾼다. `NSMenuItem.target`은 약한 참조라 항목의 `representedObject`로 붙들어 둔다.
///
/// ```swift
/// let item = NSMenuItem(title: "열기", action: nil, keyEquivalent: "")
/// MenuItemClosureTarget.attach(to: item) { … }
/// ```
final class MenuItemClosureTarget: NSObject {
    private let handler: () -> Void

    private init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    /// `item`을 클릭하면 `handler`를 부르게 한다. 항목이 살아 있는 동안 대상도 산다.
    static func attach(to item: NSMenuItem, handler: @escaping () -> Void) {
        let target = MenuItemClosureTarget(handler)
        item.target = target
        item.action = #selector(run(_:))
        item.representedObject = target
    }

    @objc private func run(_ sender: Any?) {
        handler()
    }
}
