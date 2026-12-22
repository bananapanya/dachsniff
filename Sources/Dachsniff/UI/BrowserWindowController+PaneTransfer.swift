import AppKit
import DachsniffCore

extension BrowserWindowController {
    @objc func copyToOtherPane(_ sender: Any?) { sendToPane(.copy) }
    @objc func moveToOtherPane(_ sender: Any?) { sendToPane(.move) }

    func validatePaneTransfer(_ item: NSMenuItem) -> Bool {
        let copying = item.action == #selector(copyToOtherPane(_:))
        item.title = copying ? "다른 패널에 복사" : "다른 패널로 이동"
        guard let source = transferSource else { return false }
        let targets = destinations(for: source.itemTargets)
        if layout.paneCount > 2 {
            item.title += "…"
        } else if let target = targets.first {
            let name = target.folder.lastPathComponent
            item.title = copying ? "“\(name)” 폴더에 복사" : "“\(name)” 폴더로 이동"
        }
        return !targets.isEmpty
    }

    private var transferSource: BrowserViewController? {
        guard layout.paneCount > 1, let browser = activeBrowser,
              !browser.isEditingText, !browser.interactions.isRenaming else { return nil }
        return browser
    }

    private func destinations(for urls: [URL]) -> [PaneTransferDestination] {
        let unavailable = layout.panes.compactMap { pane -> UUID? in
            let id = pane.selectedTab.id
            guard let browser = paneArea.browser(forTab: id), !browser.isShowingSearchResults else { return id }
            return nil
        }
        return layout.transferDestinations(for: urls, excluding: Set(unavailable))
    }

    private func sendToPane(_ intent: TransferIntent) {
        guard let source = transferSource else { return }
        let urls = source.itemTargets
        let targets = destinations(for: urls)
        guard let first = targets.first else { return NSSound.beep() }
        // 두 칸일 때만 목적지가 분명하다. 세 칸 이상이면 남은 후보가 하나여도 위치를 보여 준다.
        if layout.paneCount == 2 {
            transfer(urls, intent: intent, to: first)
            return
        }
        let menu = NSMenu()
        let operation = intent == .copy ? "복사" : "이동"
        for target in targets {
            let title = "\(operation) · 패널 \(target.number) · \(target.folder.path)"
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            MenuItemClosureTarget.attach(to: item) { [weak self, weak source] in
                guard let self, let source, self.activeBrowser === source,
                      self.destinations(for: urls).contains(target) else { return NSSound.beep() }
                self.transfer(urls, intent: intent, to: target)
            }
            menu.addItem(item)
        }
        let anchor = source.toolbar.view
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.isFlipped ? anchor.bounds.maxY : 0), in: anchor)
    }

    private func transfer(_ urls: [URL], intent: TransferIntent, to target: PaneTransferDestination) {
        guard let destination = paneArea.browser(forTab: target.tabID) else { return }
        let mayReplace = destination.selectionGuard(from: destination.activeView.selectedItems)
        fileOperations.perform(.transfer(urls, into: target.folder, intent: intent), window: window) { [weak destination] result in
            guard let destination, !destination.isShowingSearchResults, destination.currentURL.path == target.folder.path,
                  !result.resultURLs.isEmpty, mayReplace() else { return }
            // 작업 큐가 보내는 폴더 변경 알림으로 한 번만 다시 읽는다.
            destination.closeFolderFilter(restoreSelection: false)
            destination.pendingSelection = (result.resultURLs, false, mayReplace)
        }
    }
}
