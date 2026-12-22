import AppKit
import DachsniffCore

/// 메인 메뉴 구성.
///
/// 액션은 대상 없이 보내 응답자 체인이 고른다:
/// - 탐색(뒤로, 상위 폴더, 경로 입력 등): 활성 칸의 `BrowserViewController`.
///   포커스가 사이드바에 있어도 창이 활성 칸으로 넘긴다.
/// - 탭·분할·사이드바: 창의 `BrowserWindowController`(창의 delegate).
/// - 새 윈도우, 빠른 검색, 색인 다시 만들기, 설정, 서버에 연결: `AppDelegate`(창이 없어도 동작한다. 실제 일은 `AppCommandRouter`).
/// - 도움말 메뉴의 링크: 항목마다 붙인 클로저(`MenuItemClosureTarget`)가 브라우저로 연다.
/// - 정보 가져오기, 꺼내기, 이동 메뉴의 목적지: 활성 칸의 `BrowserViewController`(사이드바에 포커스가 있으면
///   꺼내기는 고른 볼륨 행). 다음으로 열기·공유·태그 하위 메뉴는 파일 메뉴가 열릴 때 `FileMenuController`가 채운다.
/// - 찾기(⌘F)와 상위 폴더에서 보기: 활성 칸의 `BrowserViewController`(칸 안 검색).
/// - 보기 메뉴(보기 방식, 정렬, 그룹, 미리보기, 아이콘 크기, 보기 옵션): 활성 칸의 `BrowserViewController`
///   (그 칸의 폴더 설정을 바꾸고 기억한다). 테마·모양 하위 메뉴는 `ThemeManager.shared`(대상을 정해 둔다).
/// - 파일 작업(새 폴더, 이름 변경, 휴지통 등)과 편집 메뉴의 오려두기·복사하기·붙여넣기·실행 취소:
///   첫 응답자부터 찾는다. 경로·이름 입력란을 편집 중이면 입력란이 글자 편집으로 받고,
///   아니면 활성 칸의 `BrowserViewController`가 파일 작업으로 받는다.
@MainActor
struct MainMenuBuilder {
    enum Key {
        static let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        static let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        static let left = String(Character(UnicodeScalar(NSLeftArrowFunctionKey)!))
        static let right = String(Character(UnicodeScalar(NSRightArrowFunctionKey)!))
        static let tab = "\t"
        /// ⌫(Delete). 메뉴는 Backspace 문자로 적어야 ⌘⌫로 보이고 눌린다.
        static let backspace = String(Character(UnicodeScalar(UInt8(NSBackspaceCharacter))))
        static let f2 = String(Character(UnicodeScalar(NSF2FunctionKey)!))
    }

    /// 파일 메뉴의 다음으로 열기·공유·태그를 채우는 곳. 메뉴가 붙들고 있지 않으므로 부르는 쪽이 보관한다.
    let fileMenuController: FileMenuController

    init(fileMenuController: FileMenuController? = nil) {
        self.fileMenuController = fileMenuController ?? FileMenuController()
    }

    func build() -> NSMenu {
        let main = NSMenu()
        let windows = windowMenu()
        // 열린 창 목록을 AppKit이 이 메뉴 끝에 붙인다.
        NSApp.windowsMenu = windows
        // 도움말 메뉴로 알리면 macOS가 맨 위에 메뉴 검색 칸을 붙인다.
        let help = helpMenu()
        NSApp.helpMenu = help
        for submenu in [appMenu(), fileMenu(), editMenu(), viewMenu(), goMenu(), searchMenu(), windows, help] {
            let item = NSMenuItem()
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }

    private func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Dachsniff")
        menu.addItem(item("Dachsniff에 관하여", #selector(AppDelegate.showAbout(_:))))
        menu.addItem(item("업데이트 확인…", #selector(AppDelegate.checkForUpdates(_:))))
        menu.addItem(.separator())
        menu.addItem(item("설정…", #selector(AppDelegate.showSettings(_:)), ","))
        menu.addItem(.separator())
        // 시스템 서비스(빠른 동작 포함). 선택한 파일은 탐색 화면이 내준다(`FileServicesProvider`).
        SystemServices.install(into: menu)
        menu.addItem(.separator())
        menu.addItem(item("Dachsniff 가리기", #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item("기타 가리기", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item("모두 보기", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Dachsniff 종료", #selector(NSApplication.terminate(_:)), "q"))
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
        menu.addItem(item("경로 복사", #selector(BrowserViewController.copyPath(_:)), "c", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("다른 패널에 복사", #selector(BrowserWindowController.copyToOtherPane(_:)), "c", [.control, .command]))
        menu.addItem(item("다른 패널로 이동", #selector(BrowserWindowController.moveToOtherPane(_:)), "m", [.control, .command]))
        menu.addItem(item("폴더 비교…", #selector(BrowserWindowController.compareFolders(_:))))
        menu.addItem(.separator())
        menu.addItem(item("전체 선택", #selector(NSText.selectAll(_:)), "a"))
        menu.addItem(item("선택 반전", #selector(BrowserViewController.invertSelection(_:)), "a", [.option, .command]))
        return menu
    }

    private func searchMenu() -> NSMenu {
        let menu = NSMenu(title: "검색")
        menu.addItem(item("현재 폴더 필터", #selector(BrowserViewController.filterCurrentFolder(_:)), "/", []))
        menu.addItem(item("찾기", #selector(BrowserViewController.findInPane(_:)), "f"))
        menu.addItem(item("상위 폴더에서 보기", #selector(BrowserViewController.revealInEnclosingFolder(_:)), "r", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("빠른 검색", #selector(AppDelegate.toggleQuickSearch(_:)), "f", [.command, .option]))
        menu.addItem(item("검색 설정…", #selector(AppDelegate.showSearchSettings(_:))))
        menu.addItem(item("검색 색인 다시 만들기", #selector(AppDelegate.rebuildSearchIndex(_:))))
        return menu
    }

    private func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "보기")
        // ⌘1–⌘4는 Finder와 같은 보기 방식이다(탭 선택은 ⌥⌘1–⌥⌘9).
        for (index, mode) in BrowserToolbar.modeOrder.enumerated() {
            let modeItem = item(mode.title, #selector(BrowserViewController.selectViewMode(_:)), String(index + 1))
            modeItem.tag = index + 1
            modeItem.image = NSImage(systemSymbolName: ViewModeSymbol.name(mode), accessibilityDescription: nil)
            menu.addItem(modeItem)
        }
        menu.addItem(.separator())
        menu.addItem(sortMenuItem())
        menu.addItem(groupMenuItem())
        menu.addItem(.separator())
        menu.addItem(item("사이드바 가리기", #selector(BrowserWindowController.toggleSidebarVisibility(_:)), "s", [.command, .control]))
        menu.addItem(item("미리보기 표시", #selector(BrowserViewController.togglePreviewPane(_:)), "p", [.command, .shift]))
        menu.addItem(item("숨김 파일 보기", #selector(BrowserViewController.toggleHiddenFiles(_:)), ".", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("아이콘 크게", #selector(BrowserViewController.increaseIconSize(_:)), "+"))
        // 미국 자판에서 ⌘+는 ⌘=로 눌린다. 보이지 않는 항목이 그 키를 받는다.
        let zoomIn = item("아이콘 크게", #selector(BrowserViewController.increaseIconSize(_:)), "=")
        zoomIn.isHidden = true
        zoomIn.allowsKeyEquivalentWhenHidden = true
        menu.addItem(zoomIn)
        menu.addItem(item("아이콘 작게", #selector(BrowserViewController.decreaseIconSize(_:)), "-"))
        menu.addItem(item("보기 옵션 표시", #selector(BrowserViewController.toggleViewOptions(_:)), "j"))
        menu.addItem(.separator())
        menu.addItem(ThemeMenu.appearanceItem())
        menu.addItem(ThemeMenu.themeItem())
        menu.addItem(ThemeMenu.materialItem())
        menu.addItem(.separator())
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
        parent.image = NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: nil)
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
        parent.image = NSImage(systemSymbolName: "square.grid.3x1.below.line.grid.1x2", accessibilityDescription: nil)
        parent.submenu = submenu
        return parent
    }

    private func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "윈도우")
        menu.addItem(item("최소화", #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item("확대/축소", #selector(NSWindow.performZoom(_:))))
        menu.addItem(item("작업 진행 상황", #selector(AppDelegate.showOperationProgress(_:))))
        menu.addItem(item("용량 변화…", #selector(AppDelegate.showFolderSizeChanges(_:))))
        menu.addItem(.separator())
        Self.addPaneCommands(to: menu)
        menu.addItem(.separator())
        menu.addItem(item("다음 탭", #selector(BrowserWindowController.showNextBrowserTab(_:)), Key.tab, .control))
        menu.addItem(item("이전 탭", #selector(BrowserWindowController.showPreviousBrowserTab(_:)), Key.tab, [.control, .shift]))
        menu.addItem(tabNumberItem())
        menu.addItem(item("닫은 탭 다시 열기", #selector(BrowserWindowController.reopenClosedTab(_:)), "t", [.command, .shift]))
        menu.addItem(item("탭을 새 창으로 옮기기", #selector(BrowserWindowController.moveActiveTabToNewWindow(_:))))
        menu.addItem(.separator())
        menu.addItem(item("모두 앞으로 가져오기", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }

    /// 순서는 Dachs 앱 공통 규격: 사용 설명서 · 웹사이트 · GitHub | 문제 신고 및 기능 제안 · 후원하기.
    /// 주소는 정보 창과 같은 `ProjectLink`.
    private func helpMenu() -> NSMenu {
        let menu = NSMenu(title: "도움말")
        func link(_ title: String, _ url: URL) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            MenuItemClosureTarget.attach(to: item) { NSWorkspace.shared.open(url) }
            return item
        }
        menu.addItem(link("Dachsniff 사용 설명서", ProjectLink.manual))
        menu.addItem(link(ProjectLink.website.title, ProjectLink.website.url))
        menu.addItem(link(ProjectLink.github.title, ProjectLink.github.url))
        menu.addItem(.separator())
        menu.addItem(link("문제 신고 및 기능 제안", ProjectLink.issues.url))
        menu.addItem(link(ProjectLink.sponsor.title, ProjectLink.sponsor.url))
        return menu
    }

    static func addPaneCommands(to menu: NSMenu) {
        menu.addItem(commandItem("오른쪽으로 분할", #selector(BrowserWindowController.splitPaneRight(_:)), "\\"))
        menu.addItem(commandItem("아래로 분할", #selector(BrowserWindowController.splitPaneDown(_:)), "\\", [.command, .option]))
        menu.addItem(commandItem("패널 크기 맞추기", #selector(BrowserWindowController.equalizePaneSizes(_:)), "=", [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(commandItem("다음 패널", #selector(BrowserWindowController.focusNextPane(_:)), Key.right, [.command, .option]))
        menu.addItem(commandItem("이전 패널", #selector(BrowserWindowController.focusPreviousPane(_:)), Key.left, [.command, .option]))
        menu.addItem(commandItem("패널 닫기", #selector(BrowserWindowController.closeActivePane(_:)), "w", [.command, .control]))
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

    func item(
        _ title: String,
        _ action: Selector,
        _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        Self.commandItem(title, action, key, modifiers)
    }

    static func commandItem(
        _ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        if let symbol = Self.symbols[action] {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return item
    }

    private static let symbols: [Selector: String] = [
        #selector(AppDelegate.checkForUpdates(_:)): "arrow.down.circle",
        #selector(AppDelegate.showSearchSettings(_:)): "slider.horizontal.3",
        #selector(AppDelegate.rebuildSearchIndex(_:)): "arrow.triangle.2.circlepath",
        #selector(BrowserViewController.revealInEnclosingFolder(_:)): "folder",
        #selector(BrowserWindowController.reopenClosedTab(_:)): "arrow.uturn.backward",
        #selector(AppDelegate.showSettings(_:)): "gearshape",
        #selector(AppDelegate.newWindow(_:)): "macwindow.badge.plus",
        #selector(BrowserWindowController.newBrowserTab(_:)): "plus",
        #selector(BrowserViewController.newFolderInCurrentDirectory(_:)): "folder.badge.plus",
        #selector(BrowserViewController.togglePreview(_:)): "eye",
        #selector(BrowserViewController.filterCurrentFolder(_:)): "line.3.horizontal.decrease.circle",
        #selector(BrowserViewController.findInPane(_:)): "magnifyingglass",
        #selector(AppDelegate.toggleQuickSearch(_:)): "bolt.horizontal.circle",
        #selector(BrowserViewController.getInfo(_:)): "info.circle",
        #selector(BrowserViewController.moveSelectedItemsToTrash(_:)): "trash",
        #selector(BrowserViewController.openTerminalHere(_:)): "terminal",
        #selector(BrowserViewController.goBack(_:)): "chevron.left",
        #selector(BrowserViewController.goForward(_:)): "chevron.right",
        #selector(BrowserViewController.goUp(_:)): "arrow.up",
        #selector(BrowserWindowController.toggleSidebarVisibility(_:)): "sidebar.left",
        #selector(BrowserViewController.togglePreviewPane(_:)): "sidebar.right",
        #selector(BrowserViewController.toggleHiddenFiles(_:)): "eye.slash",
        #selector(BrowserViewController.toggleViewOptions(_:)): "slider.horizontal.3",
        #selector(BrowserViewController.reloadDirectory(_:)): "arrow.clockwise",
        #selector(BrowserViewController.increaseIconSize(_:)): "plus.magnifyingglass",
        #selector(BrowserViewController.decreaseIconSize(_:)): "minus.magnifyingglass",
        #selector(BrowserWindowController.splitPaneRight(_:)): "rectangle.split.2x1",
        #selector(BrowserWindowController.splitPaneDown(_:)): "rectangle.split.1x2",
        #selector(BrowserWindowController.equalizePaneSizes(_:)): "equal",
        #selector(BrowserWindowController.closeActivePane(_:)): "xmark",
        #selector(BrowserWindowController.compareFolders(_:)): "arrow.left.arrow.right",
        #selector(AppDelegate.showFolderSizeChanges(_:)): "chart.bar",
    ]
}
