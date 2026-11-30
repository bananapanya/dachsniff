import AppKit

/// 앱 메뉴의 "서비스" 메뉴 준비.
///
/// 시스템 서비스(Automator 빠른 동작 포함)가 파일 선택에 나타나려면 두 가지가 필요하다.
/// 1. 앱이 보낼 수 있는 형식을 등록하고, 메뉴를 `NSApp.servicesMenu`로 지정한다(이 파일).
/// 2. 선택을 가진 응답자가 `validRequestor`로 답한다(`FileServicesProvider`).
@MainActor
enum SystemServices {
    /// 옛 방식 경로 목록 형식. 많은 서비스(예: "폴더에서 새로운 터미널")가 아직 이것만 받는다.
    static let filenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    /// 선택한 파일을 서비스에 내보낼 때 쓰는 클립보드 형식.
    static let sendTypes: [NSPasteboard.PasteboardType] = [.fileURL, filenamesType]

    /// "서비스" 항목과 하위 메뉴를 만들어 `NSApp.servicesMenu`로 지정하고 보낼 형식을 등록한다.
    /// 하위 메뉴의 내용은 AppKit이 채운다. 앱에서 한 번만 부른다.
    static func makeMenuItem(title: String = "서비스") -> NSMenuItem {
        let menu = NSMenu(title: title)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        NSApp.servicesMenu = menu
        NSApp.registerServicesMenuSendTypes(sendTypes, returnTypes: [])
        return item
    }

    /// 앱 메뉴(첫 번째 메뉴)의 `index` 위치에 "서비스" 항목을 넣는다. 애플 규칙은 "환경설정/구분선" 다음, "가리기" 앞의 구분선 사이다.
    /// 앞뒤 구분선은 부르는 쪽이 둔다. `index`가 범위를 넘으면 맨 끝에 넣는다.
    @discardableResult
    static func install(into appMenu: NSMenu, at index: Int? = nil) -> NSMenuItem {
        let item = makeMenuItem()
        appMenu.insertItem(item, at: min(max(index ?? appMenu.numberOfItems, 0), appMenu.numberOfItems))
        return item
    }
}
