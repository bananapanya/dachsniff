import AppKit

/// 공유(AirDrop, 메시지, 메일 등). 실제 공유 동작과 서비스 목록은 시스템의 `NSSharingService`가 맡는다.
/// 이 파일은 파일 URL로 메뉴 항목과 선택기를 만들 뿐, 사용자가 고르기 전에는 아무것도 보내지 않는다.
///
/// - 컨텍스트 메뉴·메뉴 막대: `submenuItem(for:)`. AirDrop·메시지·메일을 바로 고를 수 있고 "기타…"가 시스템 선택기를 연다.
///   시스템 선택기만 쓰려면 `standardMenuItem(for:)`(한 줄짜리 "공유…").
/// - 툴바 버튼: 버튼의 액션에서 `showPicker(for:relativeTo:)`. 마우스를 누르는 동안(액션 안)에 불러야 한다(시스템 제약).
///
/// 메뉴 항목은 필요한 객체를 스스로 들고 있으므로 따로 보관하지 않아도 된다. 선택이 바뀌면 새로 만든다.
@MainActor
enum ShareMenu {
    /// 바로 보여 줄 서비스. 확장 프로그램(메모, 미리 알림 등)은 "기타…"의 시스템 선택기에 나온다.
    /// 서비스 이름은 앱에 한국어 현지화가 없으면 영어로 나오므로 한국어 제목을 직접 정한다.
    private static let directServices: [(name: NSSharingService.Name, title: String)] = [
        (.sendViaAirDrop, "AirDrop"), (.composeMessage, "메시지"), (.composeEmail, "메일"),
    ]

    /// 보이는 동안 붙들고 있어야 하는 선택기. 새 선택기를 열면 이전 것은 놓는다.
    private static var active: (picker: NSSharingServicePicker, delegate: PickerDelegate)?

    // MARK: - 메뉴

    /// "공유" 하위 메뉴 항목. 서비스 목록은 메뉴가 열릴 때 채운다. 공유할 파일이 없으면 비활성.
    static func submenuItem(for urls: [URL]) -> NSMenuItem {
        let items = shareable(urls)
        let item = NSMenuItem(title: "공유", action: nil, keyEquivalent: "")
        item.submenu = ShareSubmenu(items: items)
        item.isEnabled = !items.isEmpty
        return item
    }

    /// 시스템 표준 "공유…" 항목. 고르면 시스템 선택기가 열린다. 공유할 파일이 없으면 비활성.
    static func standardMenuItem(for urls: [URL]) -> NSMenuItem {
        let items = shareable(urls)
        // 시스템 항목은 선택기를 representedObject로 들고 있어 따로 보관하지 않아도 된다.
        let item = NSSharingServicePicker(items: items).standardShareMenuItem
        item.title = "공유…"
        item.isEnabled = !items.isEmpty
        return item
    }

    // MARK: - 선택기

    /// `view`(보통 툴바의 공유 버튼) 옆에 공유 선택기를 띄운다. 공유할 파일이 없으면 아무것도 하지 않는다.
    static func showPicker(for urls: [URL], relativeTo view: NSView, preferredEdge: NSRectEdge = .minY) {
        let items = shareable(urls)
        guard !items.isEmpty else { return }
        let picker = NSSharingServicePicker(items: items)
        let delegate = PickerDelegate { active = nil }
        picker.delegate = delegate
        active = (picker, delegate)
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: preferredEdge)
    }

    /// 공유할 수 있는 대상. 파일 URL만 넘긴다.
    fileprivate static func shareable(_ urls: [URL]) -> [NSURL] {
        urls.filter(\.isFileURL).map { $0 as NSURL }
    }

    /// 지금 이 파일들로 실행할 수 있는 바로 보여 줄 서비스.
    fileprivate static func availableDirectServices(for items: [NSURL]) -> [(service: NSSharingService, title: String)] {
        directServices.compactMap { entry in
            guard let service = NSSharingService(named: entry.name), service.canPerform(withItems: items) else { return nil }
            return (service, entry.title)
        }
    }

    /// 선택기가 닫히면(서비스를 골랐거나 취소) 붙들고 있던 것을 놓는다.
    private final class PickerDelegate: NSObject, NSSharingServicePickerDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
            onFinish()
        }
    }
}

/// "공유" 하위 메뉴. 열릴 때 서비스 목록을 채운다.
@MainActor
final class ShareSubmenu: NSMenu, NSMenuDelegate {
    private let shareItems: [NSURL]
    private var populated = false

    init(items: [NSURL]) {
        shareItems = items
        super.init(title: "공유")
        autoenablesItems = false
        delegate = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:)는 쓰지 않는다")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        populate()
    }

    /// 항목을 채운다. 메뉴가 열릴 때 자동으로 불리며, 한 번만 채운다.
    func populate() {
        guard !populated else { return }
        populated = true
        removeAllItems()

        for (service, title) in ShareMenu.availableDirectServices(for: shareItems) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            if let image = service.image.copy() as? NSImage {
                image.size = NSSize(width: 16, height: 16)
                item.setAlwaysVisibleImage(image)
            }
            MenuItemClosureTarget.attach(to: item) { [shareItems] in service.perform(withItems: shareItems) }
            addItem(item)
        }
        if numberOfItems > 0 { addItem(.separator()) }
        let more = NSSharingServicePicker(items: shareItems).standardShareMenuItem
        more.title = "기타…"
        addItem(more)
    }
}
