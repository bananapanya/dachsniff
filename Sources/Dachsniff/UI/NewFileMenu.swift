import AppKit
import DachsniffCore

/// 기본 형식과 등록한 템플릿을 매번 같은 메뉴에 모은다. 등록 해제는 템플릿 원본에 영향이 없다.
@MainActor
final class NewFileMenu: NSMenu, NSMenuDelegate {
    private weak var browser: BrowserViewController?

    init(browser: BrowserViewController?) {
        self.browser = browser
        super.init(title: "새 파일")
        delegate = self
        menuNeedsUpdate(self)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:)는 쓰지 않는다") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        removeAllItems()
        add("텍스트 파일…", #selector(BrowserViewController.createTextFile(_:)))
        add("Markdown 파일…", #selector(BrowserViewController.createMarkdownFile(_:)))
        addItem(.separator())
        add("템플릿 파일 선택…", #selector(BrowserViewController.createFromTemplate(_:)))
        add("선택한 파일을 템플릿으로 등록", #selector(BrowserViewController.registerTemplate(_:)))
        let templates = BrowserLibrary.shared.templates
        guard !templates.isEmpty else { return }
        addItem(.separator())
        let removeMenu = NSMenu(title: "템플릿 등록 해제")
        for url in templates {
            let name = url.lastPathComponent
            add(name + "…", #selector(BrowserViewController.createFromTemplate(_:)), template: url)
            let remove = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            remove.toolTip = url.path
            MenuItemClosureTarget.attach(to: remove) { BrowserLibrary.shared.setTemplate(url, registered: false) }
            removeMenu.addItem(remove)
        }
        addItem(.separator())
        addItem(withTitle: removeMenu.title, action: nil, keyEquivalent: "").submenu = removeMenu
    }

    private func add(_ title: String, _ action: Selector, template: URL? = nil) {
        let item = addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = browser
        item.representedObject = template
        item.toolTip = template?.path
    }
}
