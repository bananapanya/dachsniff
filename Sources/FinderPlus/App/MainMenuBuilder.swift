import AppKit

/// 메인 메뉴 구성. 탐색 관련 액션은 응답자 체인을 따라 BrowserViewController가 받는다.
@MainActor
struct MainMenuBuilder {
    private enum Key {
        static let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        static let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
    }

    func build() -> NSMenu {
        let main = NSMenu()
        for submenu in [appMenu(), fileMenu(), editMenu(), viewMenu(), goMenu(), windowMenu()] {
            let item = NSMenuItem()
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }

    private func appMenu() -> NSMenu {
        let menu = NSMenu(title: "FinderPlus")
        menu.addItem(item("FinderPlus에 관하여", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        menu.addItem(.separator())
        menu.addItem(item("FinderPlus 가리기", #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item("기타 가리기", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item("모두 보기", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item("FinderPlus 종료", #selector(NSApplication.terminate(_:)), "q"))
        return menu
    }

    private func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "파일")
        menu.addItem(item("열기", #selector(BrowserViewController.openSelection(_:)), Key.down))
        menu.addItem(item("훑어보기", #selector(BrowserViewController.togglePreview(_:)), "y"))
        menu.addItem(.separator())
        menu.addItem(item("여기서 터미널 열기", #selector(BrowserViewController.openTerminalHere(_:)), "t", [.command, .option]))
        menu.addItem(item("Finder에서 보기", #selector(BrowserViewController.revealInFinder(_:)), "r", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("윈도우 닫기", #selector(NSWindow.performClose(_:)), "w"))
        return menu
    }

    private func editMenu() -> NSMenu {
        let menu = NSMenu(title: "편집")
        menu.addItem(item("실행 취소", Selector(("undo:")), "z"))
        menu.addItem(item("실행 복귀", Selector(("redo:")), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("오려두기", #selector(NSText.cut(_:)), "x"))
        menu.addItem(item("복사하기", #selector(NSText.copy(_:)), "c"))
        menu.addItem(item("붙여넣기", #selector(NSText.paste(_:)), "v"))
        menu.addItem(item("전체 선택", #selector(NSText.selectAll(_:)), "a"))
        menu.addItem(.separator())
        menu.addItem(item("경로 복사", #selector(BrowserViewController.copyPath(_:)), "c", [.command, .option]))
        return menu
    }

    private func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "보기")
        menu.addItem(item("숨김 파일 보기", #selector(BrowserViewController.toggleHiddenFiles(_:)), ".", [.command, .shift]))
        menu.addItem(item("새로 고침", #selector(BrowserViewController.reloadDirectory(_:)), "r"))
        return menu
    }

    private func goMenu() -> NSMenu {
        let menu = NSMenu(title: "이동")
        menu.addItem(item("뒤로", #selector(BrowserViewController.goBack(_:)), "["))
        menu.addItem(item("앞으로", #selector(BrowserViewController.goForward(_:)), "]"))
        menu.addItem(item("상위 폴더", #selector(BrowserViewController.goUp(_:)), Key.up))
        menu.addItem(.separator())
        menu.addItem(item("홈", #selector(BrowserViewController.goHome(_:)), "h", [.command, .shift]))
        menu.addItem(item("경로 입력…", #selector(BrowserViewController.editPath(_:)), "l"))
        return menu
    }

    private func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "윈도우")
        menu.addItem(item("최소화", #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item("확대/축소", #selector(NSWindow.performZoom(_:))))
        return menu
    }

    private func item(
        _ title: String,
        _ action: Selector,
        _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
