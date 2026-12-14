import AppKit
import DachsniffCore

// MARK: - 파일 메뉴와 이동 메뉴
//
// 단축키는 Finder를 따르되, 이 앱이 이미 정한 단축키와 겹치면 이 앱의 것을 지킨다(docs/SHORTCUTS.md).
// - ⌘I 정보 가져오기, ⌃⌘I 요약 정보 가져오기(⌃를 누르면 보임), ⌘E 꺼내기, ⌘K 서버에 연결: Finder와 같다.
// - 이동: ⇧⌘O 문서, ⇧⌘D 데스크탑, ⌥⌘L 다운로드, ⇧⌘H 홈, ⇧⌘C 컴퓨터, ⇧⌘I iCloud Drive, ⇧⌘A 응용 프로그램,
//   ⇧⌘U 유틸리티, ⇧⌘G 폴더로 이동(경로 입력과 같은 자동완성 입력란). 모두 Finder와 같고 겹치는 것이 없다.
// - Finder의 ⇧⌘R(AirDrop)은 이 앱의 "상위 폴더에서 보기"가 이미 쓰므로 AirDrop 항목은 두지 않는다(공유 메뉴의 AirDrop).

extension MainMenuBuilder {
    func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "파일")
        menu.addItem(item("새 윈도우", #selector(AppDelegate.newWindow(_:)), "n"))
        menu.addItem(item("새 탭", #selector(BrowserWindowController.newBrowserTab(_:)), "t"))
        menu.addItem(.separator())
        menu.addItem(FileCreationMenu.make())
        menu.addItem(item("새 폴더", #selector(BrowserViewController.newFolderInCurrentDirectory(_:)), "n", [.command, .shift]))
        menu.addItem(item("선택 항목으로 새 폴더…", #selector(BrowserViewController.groupSelection(_:)), "n", [.control, .command]))
        menu.addItem(.separator())
        menu.addItem(item("열기", #selector(BrowserViewController.openSelection(_:)), Key.down))
        menu.addItem(fileMenuController.openWithItem)
        menu.addItem(fileMenuController.packageItem)
        menu.addItem(fileMenuController.originalItem)
        menu.addItem(item("새 탭에서 열기", #selector(BrowserViewController.openSelectionInNewTab(_:))))
        menu.addItem(item("오른쪽 패널에서 열기", #selector(BrowserViewController.openSelectionInSplit(_:))))
        menu.addItem(item("훑어보기", #selector(BrowserViewController.togglePreview(_:)), "y"))
        menu.addItem(.separator())
        menu.addItem(item("정보 가져오기", #selector(BrowserViewController.getInfo(_:)), "i"))
        let summary = item("요약 정보 가져오기", #selector(BrowserViewController.getSummaryInfo(_:)), "i", [.command, .control])
        summary.isAlternate = true
        menu.addItem(summary)
        // Return은 열기라(docs/SHORTCUTS.md) 이름 변경은 F2다. 이미 선택된 이름을 천천히 다시 눌러도 된다.
        menu.addItem(item("이름 변경", #selector(BrowserViewController.renameSelectedItem(_:)), Key.f2, []))
        menu.addItem(item("복제", #selector(BrowserViewController.duplicateSelectedItems(_:)), "d"))
        menu.addItem(item("가상본 만들기", #selector(BrowserViewController.makeAliasOfSelectedItems(_:)), "a", [.command, .control]))
        menu.addItem(item("압축", #selector(BrowserViewController.compressSelectedItems(_:))))
        menu.addItem(fileMenuController.extractItem)
        menu.addItem(.separator())
        menu.addItem(fileMenuController.shareItem)
        menu.addItem(fileMenuController.tagAnchor)
        menu.addItem(item("휴지통으로 이동", #selector(BrowserViewController.moveSelectedItemsToTrash(_:)), Key.backspace))
        // 활성 칸의 볼륨(또는 사이드바에서 고른 볼륨). 제목은 검사에서 "“이름” 꺼내기"가 된다.
        menu.addItem(item("꺼내기", #selector(BrowserViewController.ejectVolumes(_:)), "e"))
        menu.addItem(.separator())
        menu.addItem(item("탭 닫기", #selector(BrowserWindowController.closeBrowserTab(_:)), "w"))
        menu.addItem(item("윈도우 닫기", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]))
        menu.delegate = fileMenuController
        return menu
    }

    func goMenu() -> NSMenu {
        let menu = NSMenu(title: "이동")
        menu.addItem(item("뒤로", #selector(BrowserViewController.goBack(_:)), "["))
        menu.addItem(item("앞으로", #selector(BrowserViewController.goForward(_:)), "]"))
        menu.addItem(item("상위 폴더", #selector(BrowserViewController.goUp(_:)), Key.up))
        menu.addItem(item("폴더로 이동…", #selector(BrowserViewController.editPath(_:)), "g", [.command, .shift]))
        // 두 단축키 모두 같은 경로 입력란을 연다.
        let editPath = item("경로 입력…", #selector(BrowserViewController.editPath(_:)), "l")
        editPath.isHidden = true
        editPath.allowsKeyEquivalentWhenHidden = true
        menu.addItem(editPath)
        menu.addItem(.separator())
        let shortcuts: [GoDestination: (String, NSEvent.ModifierFlags)] = [
            .documents: ("o", [.command, .shift]), .desktop: ("d", [.command, .shift]), .downloads: ("l", [.command, .option]),
            .computer: ("c", [.command, .shift]), .iCloudDrive: ("i", [.command, .shift]),
            .applications: ("a", [.command, .shift]), .utilities: ("u", [.command, .shift]),
        ]
        for destination in GoDestination.allCases {
            guard destination != .home else {
                menu.addItem(item("홈", #selector(BrowserViewController.goHome(_:)), "h", [.command, .shift]))
                continue
            }
            let (key, modifiers) = shortcuts[destination] ?? ("", [])
            let destinationItem = item(destination.title, #selector(BrowserViewController.goToDestination(_:)), key, modifiers)
            destinationItem.tag = destination.menuTag
            menu.addItem(destinationItem)
        }
        menu.addItem(item("최근 사용 항목", #selector(BrowserViewController.showRecents(_:))))
        menu.addItem(item("휴지통", #selector(BrowserViewController.showTrash(_:))))
        menu.addItem(.separator())
        menu.addItem(item("네트워크", #selector(BrowserViewController.showNetwork(_:))))
        menu.addItem(item("서버에 연결…", #selector(AppDelegate.connectToServer(_:)), "k"))
        menu.addItem(.separator())
        menu.addItem(item("즐겨찾기에 추가", #selector(BrowserViewController.addToFavorites(_:)), "t", [.command, .control]))
        menu.addItem(item("여기서 터미널 열기", #selector(BrowserViewController.openTerminalHere(_:)), "t", [.command, .option]))
        menu.addItem(item("Finder에서 보기", #selector(BrowserViewController.revealInFinder(_:)), "r", [.command, .option]))
        return menu
    }
}
