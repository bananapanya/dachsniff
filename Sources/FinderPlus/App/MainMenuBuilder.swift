import AppKit
import FinderPlusCore

/// 메인 메뉴 구성.
///
/// 액션은 대상 없이 보내 응답자 체인이 고른다:
/// - 탐색(뒤로, 상위 폴더, 경로 입력 등): 활성 칸의 `BrowserViewController`.
///   포커스가 사이드바에 있어도 창이 활성 칸으로 넘긴다.
/// - 탭·분할·사이드바: 창의 `BrowserWindowController`(창의 delegate).
/// - 새 윈도우, 퀵서치, 색인 다시 만들기: `AppDelegate`(창이 없어도 동작한다).
/// - 찾기(⌘F)와 상위 폴더에서 보기: 활성 칸의 `BrowserViewController`(칸 안 검색).
/// - 보기 메뉴(보기 방식, 정렬, 그룹, 미리보기, 아이콘 크기, 보기 옵션): 활성 칸의 `BrowserViewController`
///   (그 칸의 폴더 설정을 바꾸고 기억한다).
/// - 파일 작업(새 폴더, 이름 변경, 휴지통 등)과 편집 메뉴의 오려두기·복사하기·붙여넣기·실행 취소:
///   첫 응답자부터 찾는다. 경로·이름 입력란을 편집 중이면 입력란이 글자 편집으로 받고,
///   아니면 활성 칸의 `BrowserViewController`가 파일 작업으로 받는다.
@MainActor
struct MainMenuBuilder {
    private enum Key {
        static let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        static let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        static let left = String(Character(UnicodeScalar(NSLeftArrowFunctionKey)!))
        static let right = String(Character(UnicodeScalar(NSRightArrowFunctionKey)!))
        static let tab = "\t"
        /// ⌫(Delete). 메뉴는 Backspace 문자로 적어야 ⌘⌫로 보이고 눌린다.
        static let backspace = String(Character(UnicodeScalar(UInt8(NSBackspaceCharacter))))
        static let f2 = String(Character(UnicodeScalar(NSF2FunctionKey)!))
    }

    func build() -> NSMenu {
        let main = NSMenu()
        let windows = windowMenu()
        // 열린 창 목록을 AppKit이 이 메뉴 끝에 붙인다.
        NSApp.windowsMenu = windows
        for submenu in [appMenu(), fileMenu(), editMenu(), viewMenu(), goMenu(), windows] {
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
        menu.addItem(item("퀵서치 색인 다시 만들기", #selector(AppDelegate.rebuildSearchIndex(_:))))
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
        menu.addItem(item("새 윈도우", #selector(AppDelegate.newWindow(_:)), "n"))
        menu.addItem(item("새 탭", #selector(BrowserWindowController.newBrowserTab(_:)), "t"))
        menu.addItem(item("새 폴더", #selector(BrowserViewController.newFolderInCurrentDirectory(_:)), "n", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("열기", #selector(BrowserViewController.openSelection(_:)), Key.down))
        menu.addItem(item("새 탭에서 열기", #selector(BrowserViewController.openSelectionInNewTab(_:))))
        menu.addItem(item("오른쪽 분할에서 열기", #selector(BrowserViewController.openSelectionInSplit(_:))))
        menu.addItem(item("훑어보기", #selector(BrowserViewController.togglePreview(_:)), "y"))
        menu.addItem(.separator())
        // ⌘F는 칸 안 Spotlight 검색(Finder의 찾기), ⌥⌘F는 앱 전체의 퀵서치 창(파일명 색인).
        menu.addItem(item("찾기", #selector(BrowserViewController.findInPane(_:)), "f"))
        menu.addItem(item("퀵서치", #selector(AppDelegate.toggleQuickSearch(_:)), "f", [.command, .option]))
        menu.addItem(item("상위 폴더에서 보기", #selector(BrowserViewController.revealInEnclosingFolder(_:)), "r", [.command, .shift]))
        menu.addItem(.separator())
        // Return은 열기라(README) 이름 변경은 F2다. 이미 선택된 이름을 천천히 다시 눌러도 된다.
        menu.addItem(item("이름 변경", #selector(BrowserViewController.renameSelectedItem(_:)), Key.f2, []))
        menu.addItem(item("복제", #selector(BrowserViewController.duplicateSelectedItems(_:)), "d"))
        menu.addItem(item("가상본 만들기", #selector(BrowserViewController.makeAliasOfSelectedItems(_:)), "a", [.command, .control]))
        menu.addItem(item("압축", #selector(BrowserViewController.compressSelectedItems(_:))))
        menu.addItem(.separator())
        menu.addItem(item("휴지통으로 이동", #selector(BrowserViewController.moveSelectedItemsToTrash(_:)), Key.backspace))
        menu.addItem(.separator())
        menu.addItem(item("즐겨찾기에 추가", #selector(BrowserViewController.addToFavorites(_:)), "t", [.command, .control]))
        menu.addItem(.separator())
        menu.addItem(item("여기서 터미널 열기", #selector(BrowserViewController.openTerminalHere(_:)), "t", [.command, .option]))
        menu.addItem(item("Finder에서 보기", #selector(BrowserViewController.revealInFinder(_:)), "r", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("탭 닫기", #selector(BrowserWindowController.closeBrowserTab(_:)), "w"))
        menu.addItem(item("윈도우 닫기", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]))
        return menu
    }

    private func editMenu() -> NSMenu {
        let menu = NSMenu(title: "편집")
        // 제목은 검사할 때 "이동 실행 취소"처럼 바뀐다(파일 작업) 또는 글자 편집이 정한다.
        menu.addItem(item("실행 취소", #selector(BrowserViewController.undo(_:)), "z"))
        menu.addItem(item("실행 복귀", #selector(BrowserViewController.redo(_:)), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("오려두기", #selector(NSText.cut(_:)), "x"))
        menu.addItem(item("복사하기", #selector(NSText.copy(_:)), "c"))
        menu.addItem(item("붙여넣기", #selector(NSText.paste(_:)), "v"))
        // ⌥를 누르면 붙여넣기 자리에 보인다(Finder와 같다).
        let moveHere = item("항목을 여기로 이동", #selector(BrowserViewController.moveCopiedItemsHere(_:)), "v", [.command, .option])
        moveHere.isAlternate = true
        menu.addItem(moveHere)
        menu.addItem(item("전체 선택", #selector(NSText.selectAll(_:)), "a"))
        menu.addItem(.separator())
        menu.addItem(item("경로 복사", #selector(BrowserViewController.copyPath(_:)), "c", [.command, .option]))
        return menu
    }

    private func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "보기")
        // ⌘1–⌘4는 Finder와 같은 보기 방식이다(탭 선택은 ⌥⌘1–⌥⌘9).
        for (index, mode) in BrowserToolbar.modeOrder.enumerated() {
            let modeItem = item(mode.title, #selector(BrowserViewController.selectViewMode(_:)), String(index + 1))
            modeItem.tag = index + 1
            menu.addItem(modeItem)
        }
        menu.addItem(.separator())
        menu.addItem(sortMenuItem())
        menu.addItem(groupMenuItem())
        menu.addItem(.separator())
        menu.addItem(item("미리보기 보기", #selector(BrowserViewController.togglePreviewPane(_:)), "p", [.command, .shift]))
        menu.addItem(item("크게", #selector(BrowserViewController.increaseIconSize(_:)), "+"))
        // 미국 자판에서 ⌘+는 ⌘=로 눌린다. 보이지 않는 항목이 그 키를 받는다.
        let zoomIn = item("크게", #selector(BrowserViewController.increaseIconSize(_:)), "=")
        zoomIn.isHidden = true
        zoomIn.allowsKeyEquivalentWhenHidden = true
        menu.addItem(zoomIn)
        menu.addItem(item("작게", #selector(BrowserViewController.decreaseIconSize(_:)), "-"))
        menu.addItem(item("보기 옵션 보기", #selector(BrowserViewController.toggleViewOptions(_:)), "j"))
        menu.addItem(.separator())
        menu.addItem(item("사이드바 가리기", #selector(BrowserWindowController.toggleSidebarVisibility(_:)), "s", [.command, .control]))
        menu.addItem(.separator())
        menu.addItem(item("숨김 파일 보기", #selector(BrowserViewController.toggleHiddenFiles(_:)), ".", [.command, .shift]))
        menu.addItem(item("새로 고침", #selector(BrowserViewController.reloadDirectory(_:)), "r"))
        return menu
    }

    private func sortMenuItem() -> NSMenuItem {
        let submenu = NSMenu(title: "정렬 기준")
        let keys: [(SortKey, String)] = [(.name, "이름"), (.kind, "종류"), (.modified, "수정일"), (.created, "생성일"), (.size, "크기")]
        for (key, title) in keys {
            let sortItem = item(title, #selector(BrowserViewController.selectSortKey(_:)))
            sortItem.representedObject = key.rawValue
            submenu.addItem(sortItem)
        }
        submenu.addItem(.separator())
        for (tag, title) in ["오름차순", "내림차순"].enumerated() {
            let orderItem = item(title, #selector(BrowserViewController.selectSortOrder(_:)))
            orderItem.tag = tag
            submenu.addItem(orderItem)
        }
        let parent = NSMenuItem(title: "정렬 기준", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
    }

    private func groupMenuItem() -> NSMenuItem {
        let submenu = NSMenu(title: "그룹")
        for grouping in Grouping.allCases {
            let groupItem = item(grouping.title, #selector(BrowserViewController.selectGrouping(_:)))
            groupItem.representedObject = grouping.rawValue
            submenu.addItem(groupItem)
        }
        let parent = NSMenuItem(title: "그룹", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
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
        menu.addItem(item("작업 진행 상황", #selector(AppDelegate.showOperationProgress(_:))))
        menu.addItem(.separator())
        menu.addItem(item("오른쪽으로 분할", #selector(BrowserWindowController.splitPaneRight(_:)), "\\"))
        menu.addItem(item("아래로 분할", #selector(BrowserWindowController.splitPaneDown(_:)), "\\", [.command, .option]))
        menu.addItem(item("칸 닫기", #selector(BrowserWindowController.closeActivePane(_:)), "w", [.command, .control]))
        menu.addItem(item("다음 칸", #selector(BrowserWindowController.focusNextPane(_:)), Key.right, [.command, .option]))
        menu.addItem(item("이전 칸", #selector(BrowserWindowController.focusPreviousPane(_:)), Key.left, [.command, .option]))
        menu.addItem(item("칸 크기 균등하게", #selector(BrowserWindowController.equalizePaneSizes(_:)), "=", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("다음 탭", #selector(BrowserWindowController.showNextBrowserTab(_:)), Key.tab, .control))
        menu.addItem(item("이전 탭", #selector(BrowserWindowController.showPreviousBrowserTab(_:)), Key.tab, [.control, .shift]))
        menu.addItem(tabNumberItem())
        menu.addItem(.separator())
        menu.addItem(item("모두 앞으로 가져오기", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }

    /// ⌥⌘1–⌥⌘8은 그 순서의 탭, ⌥⌘9는 마지막 탭. 번호는 `tag`로 넘긴다.
    /// ⌘1–⌘4는 보기 방식(Finder와 같다)이라 ⌥를 더한다. ⌃1–⌃9는 시스템의 데스크탑 전환이라 피한다.
    private func tabNumberItem() -> NSMenuItem {
        let submenu = NSMenu(title: "탭 선택")
        for number in 1...9 {
            let title = number == 9 ? "마지막 탭" : "탭 \(number)"
            let menuItem = item(title, #selector(BrowserWindowController.selectBrowserTabByNumber(_:)), String(number), [.command, .option])
            menuItem.tag = number
            submenu.addItem(menuItem)
        }
        let parent = NSMenuItem(title: "탭 선택", action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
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
