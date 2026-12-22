import AppKit
import Quartz
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 창, 탭, 사이드바, 메뉴 명령.
extension BrowsingUITests {
    func windowController(_ layout: PaneLayout, favorites: [URL] = []) -> BrowserWindowController {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-fav-\(UUID().uuidString).json")
        return BrowserWindowController(
            state: WindowState(layout: layout), favorites: FavoritesStore(fileURL: file, defaults: favorites), volumes: VolumeMonitor(),
            fileOperations: FileOperationCoordinator(pasteboard: PasteboardService(pasteboard: DebugSnapshot.pasteboard)))
    }

    private func menuItem(_ action: Selector, in menu: NSMenu) -> NSMenuItem? {
        menu.items.lazy.compactMap { $0.action == action ? $0 : $0.submenu.flatMap { self.menuItem(action, in: $0) } }.first
    }

    /// 퀵서치에서 검색어를 지우려고 누른 ⌘⌫가 뒤의 탐색 창에서 고른 파일을 휴지통으로 보내면 안 된다.
    @Test func browserIgnoresMenuCommandsTypedInOtherPanels() throws {
        let previous = NSApp.mainMenu
        defer { NSApp.mainMenu = previous }
        let builder = MainMenuBuilder()
        let menu = builder.build()
        NSApp.mainMenu = menu
        let trash = try #require(menuItem(#selector(BrowserViewController.moveSelectedItemsToTrash(_:)), in: menu))
        let browser = window(NSViewController())
        let helper = NSPanel(contentRect: .zero, styleMask: [.titled, .utilityWindow], backing: .buffered, defer: true)
        helper.becomesKeyOnlyIfNeeded = true
        let search = QuickSearchViewController(service: SearchIndexService(roots: ["/tmp/dachsniff-ui-none"]))
        let searchWindow = window(search)
        defer { [browser, searchWindow].forEach { $0.close() } }
        let preview = PreviewPanelStub(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)

        #expect(!browser.acceptsMenuCommand(trash, keyWindow: QuickSearchPanel(contentRect: .zero)))
        #expect(!browser.acceptsMenuCommand(trash, keyWindow: NSPanel()))
        #expect(browser.acceptsMenuCommand(trash, keyWindow: browser))
        #expect(browser.acceptsMenuCommand(trash, keyWindow: helper))
        // 전체 화면에서는 도구 막대가 패널이 아닌 다른 창에 있다.
        #expect(browser.acceptsMenuCommand(trash, keyWindow: NSWindow()))
        // 훑어보기는 어느 창의 항목을 보여 주는지에 달렸다.
        #expect(browser.acceptsMenuCommand(trash, keyWindow: preview))
        preview.source = browser.contentViewController
        #expect(browser.acceptsMenuCommand(trash, keyWindow: preview))
        preview.source = search
        #expect(!browser.acceptsMenuCommand(trash, keyWindow: preview))
        // 문맥 메뉴는 그 창을 직접 눌러 연 것이다.
        let context = NSMenu()
        let item = context.addItem(withTitle: "휴지통으로 이동", action: trash.action, keyEquivalent: "")
        #expect(browser.acceptsMenuCommand(item, keyWindow: NSPanel()))
    }

    /// 창을 띄우지 않아도 항목을 보여 주는 화면을 정할 수 있는 훑어보기 패널.
    private final class PreviewPanelStub: QLPreviewPanel {
        var source: NSViewController?
        override var currentController: Any! { source }
    }

    /// 화면을 가득 채운 창에서 새 창을 열면 비켜 놓은 만큼 화면 밖으로 나갔다.
    @Test func newWindowStaysOnScreenWhenCascading() throws {
        let window = window(NSViewController())
        defer { window.close() }
        let visible = NSRect(x: 100, y: 50, width: 900, height: 700)

        window.setFrame(NSRect(x: 200, y: 200, width: 400, height: 300), display: false)
        WorkspaceCoordinator.cascade(window, from: WindowFrame(window.frame), in: visible)
        #expect(window.frame.minX > 200 && window.frame.minY < 200)
        #expect(window.frame.size == NSSize(width: 400, height: 300) && visible.contains(window.frame))

        window.setFrame(visible, display: false)
        WorkspaceCoordinator.cascade(window, from: WindowFrame(visible), in: visible)
        #expect(window.frame == visible)
    }

    @Test func quickSearchShortcutsWorkWhileTypingKorean() throws {
        let search = QuickSearchViewController(service: SearchIndexService(roots: ["/tmp/dachsniff-ui-none"]))
        _ = search.view
        var closed = false
        search.onClose = { closed = true }
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
            characters: "w", charactersIgnoringModifiers: "ㅈ", isARepeat: false, keyCode: 13))

        #expect(search.handleKeyEquivalent(event))
        #expect(closed)
    }

    @Test func renamingKeepsArrowShortcutsForText() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (controller, window) = await browser(folder)
        defer { window.close() }
        let up = NSMenuItem(title: "", action: #selector(BrowserViewController.goUp(_:)), keyEquivalent: "")
        let open = NSMenuItem(title: "", action: #selector(BrowserViewController.openSelection(_:)), keyEquivalent: "")
        controller.activeView.select([folder.appendingPathComponent("a.txt")])
        #expect(controller.validateMenuItem(up) && controller.validateMenuItem(open))

        controller.activeView.beginRenaming(folder.appendingPathComponent("a.txt"))

        #expect(controller.interactions.isRenaming)
        #expect(!controller.validateMenuItem(up) && !controller.validateMenuItem(open))
    }

    @Test func sidebarArrowKeysPassRowsThatOpenSheets() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = windowController(PaneLayout(url: folder), favorites: [folder])
        defer { controller.close() }
        let sidebar = controller.sidebar
        let table = sidebar.outlineView
        var opened: [String] = []
        sidebar.onShortcut = { opened.append($0.title) }
        sidebar.onSelectTag = { opened.append($0.name) }
        let recents = table.row(forItem: sidebar.shortcuts[0])

        table.selectRowIndexes(IndexSet(integer: recents), byExtendingSelection: false)
        #expect(opened.isEmpty)

        table.keyDown(with: key("\r", code: 36, in: try #require(controller.window)))
        #expect(opened == ["최근 사용 항목"])
    }

    /// 볼륨을 즐겨찾기에도 넣었을 때 볼륨 행을 고르면 즐겨찾기 행으로 되돌아가, 그 아래로 내려갈 수 없었다.
    @Test func sidebarKeepsTheChosenRowWhenTwoRowsShareAFolder() async throws {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let controller = windowController(PaneLayout(url: FileManager.default.temporaryDirectory), favorites: [root])
        defer { controller.close() }
        let sidebar = controller.sidebar
        await wait { sidebar.volumeItems.contains { $0.pathKey == "/" } }
        let volume = try #require(sidebar.volumeItems.first { $0.pathKey == "/" })
        let row = sidebar.outlineView.row(forItem: volume)

        sidebar.outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)

        #expect(controller.activeBrowser?.currentURL.path == "/")
        #expect(sidebar.outlineView.selectedRow == row)
    }

    /// 잘못 만든 태그도 목록에 계속 남으므로 뺄 수 있어야 한다. 표준 색 태그는 빼지 않는다.
    @Test func customTagsCanBeRemovedFromTheSidebar() throws {
        let files = ["tags", "fav"].map {
            FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-\($0)-\(UUID().uuidString).json")
        }
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        let tags = TagCenter(customTags: CustomTagStore(fileURL: files[0]))
        tags.customTags.remember([FinderTag(name: "프로젝트", color: .none)])
        let sidebar = SidebarViewController(
            favorites: FavoritesStore(fileURL: files[1], defaults: []), volumes: VolumeMonitor(), tags: tags)
        let window = window(sidebar)
        defer { window.close() }
        let custom = try #require(sidebar.tagItems.last)
        #expect(custom.title == "프로젝트")
        #expect(sidebar.contextMenuItems(for: sidebar.tagItems[0]).count == 1)

        let remove = try #require(sidebar.contextMenuItems(for: custom).last)
        #expect(remove.title == "목록에서 제거")
        NSApp.sendAction(try #require(remove.action), to: remove.target, from: remove)

        #expect(tags.customTags.tags.isEmpty)
        #expect(!sidebar.tagItems.contains { $0.title == "프로젝트" })
    }

    @Test func tabsCanBeChosenAndClosedWithAccessibility() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        var layout = PaneLayout(url: folder)
        let first = layout.activeTab.id
        let added = layout.addTab(url: folder, toPane: layout.activePaneID)
        let second = try #require(added)
        let controller = windowController(layout)
        defer { controller.close() }

        let tab = try #require(controller.paneArea.tabItemView(forTab: first))
        #expect(tab.accessibilityPerformPress())
        #expect(controller.layout.activeTab.id == first)

        let close = try #require(tab.accessibilityCustomActions()?.first)
        #expect(close.handler?() == true)
        #expect(controller.layout.panes.flatMap(\.tabs).map(\.id) == [second])
        #expect(!controller.closedTabs.isEmpty)
    }

    @Test func refusedTabCloseIsNotRemembered() throws {
        let controller = windowController(PaneLayout(url: FileManager.default.temporaryDirectory))
        defer { controller.close() }

        controller.closeTab(controller.layout.activeTab.id)

        #expect(controller.closedTabs.isEmpty)
    }

    @Test func fullScreenKeepsTheNormalWindowFrame() throws {
        let controller = windowController(PaneLayout(url: FileManager.default.temporaryDirectory))
        defer { controller.close() }
        let window = try #require(controller.window)
        let normal = controller.state.frame
        let note = Notification(name: NSWindow.willEnterFullScreenNotification, object: window)

        controller.windowWillEnterFullScreen(note)
        window.setFrame(NSRect(x: 0, y: 0, width: 1400, height: 900), display: false)
        #expect(controller.state.frame == normal)

        controller.windowDidExitFullScreen(note)
        #expect(controller.state.frame?.width == Double(window.frame.width))
    }

    /// 디스크보다 앱이 먼저 켜졌을 때: 디스크가 붙으면 기다리던 탭이 스스로 읽는다.
    @Test func waitingTabLoadsWhenItsVolumeAppears() async throws {
        let volume = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: volume) }
        let project = volume.appendingPathComponent("project", isDirectory: true)
        let controller = windowController(PaneLayout(url: project))
        defer { controller.close() }
        let browser = try #require(controller.activeBrowser)
        await wait { browser.folderError != nil }
        #expect(browser.folderError != nil)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try Data().write(to: project.appendingPathComponent("a.txt"))

        controller.reloadTabs(in: volume)

        await wait { browser.shownFolder?.items.count == 1 }
        #expect(browser.shownFolder?.items.map(\.name) == ["a.txt"])
    }
}
