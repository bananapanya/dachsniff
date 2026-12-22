import AppKit
import DachsniffCore

@MainActor
enum FileCreationMenu {
    static func make(_ target: BrowserViewController? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: "새 파일", action: nil, keyEquivalent: "")
        item.submenu = NewFileMenu(browser: target)
        return item
    }

    static func extract(_ target: BrowserViewController? = nil) -> NSMenuItem {
        submenu("압축 풀기", target, [
            ("여기에 풀기", #selector(BrowserViewController.extractHere(_:))),
            ("위치를 선택하여 풀기…", #selector(BrowserViewController.extractTo(_:))),
            ("새 폴더에 풀기", #selector(BrowserViewController.extractInFolder(_:)))
        ])
    }

    private static func submenu(_ title: String, _ target: BrowserViewController?, _ actions: [(String, Selector)]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        for (label, action) in actions {
            menu.addItem(withTitle: label, action: action, keyEquivalent: "").target = target
        }
        item.submenu = menu
        return item
    }
}

extension BrowserViewController {
    var groupingParent: URL? {
        let urls = itemTargets
        guard let parent = urls.first?.deletingLastPathComponent(),
              urls.allSatisfy({ $0.deletingLastPathComponent().path == parent.path }) else { return nil }
        return parent
    }

    @objc func groupSelection(_ sender: Any?) {
        let urls = itemTargets
        guard let parent = groupingParent, let window = view.window else { return }
        NamePrompt.show(in: window, title: "\(urls.count)개 항목으로 새 폴더 만들기", suggestion: "무제 폴더") { [weak self] name in
            self?.perform(.group(urls, in: parent, name: name))
        }
    }

    @objc func createTextFile(_ sender: Any?) { createFile("무제.txt") }
    @objc func createMarkdownFile(_ sender: Any?) { createFile("무제.md") }

    @objc func registerTemplate(_ sender: Any?) {
        guard let url = itemTargets.first else { return }
        BrowserLibrary.shared.setTemplate(url, registered: true)
    }

    @objc func createFromTemplate(_ sender: Any?) {
        if let template = (sender as? NSMenuItem)?.representedObject as? URL {
            createFile(template.lastPathComponent, template: template)
            return
        }
        guard let window = view.window else { return }
        let panel = NSOpenPanel()
        panel.prompt = "템플릿으로 사용"
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let template = panel.url else { return }
            self?.createFile(template.lastPathComponent, template: template)
        }
    }

    private func createFile(_ suggestion: String, template: URL? = nil) {
        guard !isShowingSearchResults, let window = view.window else { return }
        let folder = currentURL
        NamePrompt.show(in: window, title: "새 파일 만들기", suggestion: suggestion) { [weak self] name in
            self?.perform(.newFile(in: folder, name: name, template: template))
        }
    }

    var canExtract: Bool { Self.canExtract(activeView.actionItems) }

    static func canExtract(_ items: [FileItem]) -> Bool {
        !items.isEmpty && items.allSatisfy { item in
            guard !item.isDirectory, !item.isLink else { return false }
            let name = item.url.lastPathComponent.lowercased()
            return [".zip", ".tar", ".tgz", ".tbz", ".txz", ".tar.gz", ".tar.bz2", ".tar.xz"].contains { name.hasSuffix($0) }
        }
    }

    @objc func extractHere(_ sender: Any?) { extract(itemTargets, newFolder: false) }
    @objc func extractInFolder(_ sender: Any?) { extract(itemTargets, newFolder: true) }

    @objc func extractTo(_ sender: Any?) {
        guard let window = view.window else { return }
        let urls = itemTargets
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "압축 풀기"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.extract(urls, in: url, newFolder: false)
        }
    }

    private func extract(_ urls: [URL], in folder: URL? = nil, newFolder: Bool) {
        for url in urls {
            perform(.extract(url, into: folder ?? url.deletingLastPathComponent(), newFolder: newFolder))
        }
    }

    @objc func showPackageContents(_ sender: Any?) {
        guard let item = activeView.actionItems.first, item.isPackage, item.isDirectory else { return }
        navigate(to: item.url)
    }

    @objc func revealOriginal(_ sender: Any?) {
        guard let link = itemTargets.first else { return }
        let folder = currentURL
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let target = (try? FileInfoLoader().load(link))?.linkTarget?.resolvingSymlinksInPath()
            let reachable = target.flatMap { try? $0.checkResourceIsReachable() } == true
            DispatchQueue.main.async {
                // 찾는 사이 다른 폴더로 갔으면 탭을 다시 옮기지 않는다.
                guard let self, self.currentURL == folder else { return }
                guard reachable, let target else {
                    self.statusLabel.stringValue = "원본을 찾을 수 없습니다."
                    return
                }
                self.reveal([target])
            }
        }
    }
}

@MainActor
enum NamePrompt {
    static func show(in window: NSWindow, title: String, suggestion: String, submit: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(string: suggestion)
        field.frame = NSRect(x: 0, y: 0, width: 330, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "만들기")
        alert.addButton(withTitle: "취소")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            submit(field.stringValue)
        }
        field.selectText(nil)
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: (FinderNaming.split(suggestion).base as NSString).length)
    }
}
