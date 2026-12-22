import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 경로 바: 입력한 경로로 가기, 디스크가 늦게 답할 때의 표시.
extension BrowsingUITests {
    private func submit(_ text: String, in browser: BrowserViewController) {
        browser.pathBar.beginEditing()
        browser.pathBar.inputField.stringValue = text
        press(#selector(NSResponder.insertNewline(_:)), in: browser)
    }

    private func press(_ command: Selector, in browser: BrowserViewController) {
        _ = browser.pathBar.control(browser.pathBar.inputField, textView: NSTextView(), doCommandBy: command)
    }

    @Test func typedFolderOpensAndTypedFileIsSelected() async throws {
        let folder = try temporaryFolder(["a.txt", "b.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let sub = folder.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let (browser, window) = await browser(folder)
        defer { window.close() }
        submit(sub.path, in: browser)
        await wait { browser.currentURL.path == sub.path }
        #expect(browser.currentURL.path == sub.path)
        #expect(!browser.pathBar.isEditingPath)
        #expect(browser.isFocusInContent)

        submit("'\(folder.path)/b.txt'", in: browser)
        await wait { browser.activeView.selectedItems.map(\.name) == ["b.txt"] }
        #expect(browser.currentURL.path == folder.path)
        #expect(browser.activeView.selectedItems.map(\.name) == ["b.txt"])
    }

    @Test func wrongPathKeepsEditing() async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        submit("/없는 폴더", in: browser)
        await wait { browser.statusLabel.stringValue.contains("없는 폴더") }
        #expect(browser.statusLabel.stringValue.contains("없는 폴더"))
        #expect(browser.pathBar.isEditingPath)
        #expect(browser.currentURL.path == folder.path)
    }

    /// 확인하는 동안 Esc를 누르거나 글자를 고치면 가지 않는다.
    @Test(arguments: [true, false]) func cancelledPathDoesNotNavigate(escape: Bool) async throws {
        let folder = try temporaryFolder([])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (browser, window) = await browser(folder)
        defer { window.close() }
        submit("/", in: browser)
        if escape {
            press(#selector(NSResponder.cancelOperation(_:)), in: browser)
        } else {
            browser.pathBar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        }
        await pause(0.3)
        #expect(browser.currentURL.path == folder.path)
        #expect(browser.pathBar.isEditingPath == !escape)
    }

    /// AppKit이 만드는 것과 같은 폴더들을 보여 주고, 누르면 갈 곳을 안다.
    @Test func slowFolderIsShownByName() async throws {
        let folder = try temporaryFolder([]).appendingPathComponent("하위 폴더", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let home = FileManager.default.homeDirectoryForCurrentUser
        for url in [folder, home, home.appendingPathComponent("Documents", isDirectory: true), URL(fileURLWithPath: "/Volumes/없는 볼륨/a", isDirectory: true)] {
            let bars = [true, false].map { responds in
                let bar = PathBarController()
                bar.view.frame = NSRect(x: 0, y: 0, width: 2_000, height: 28)
                bar.responds = { _ in responds }
                bar.show(url)
                return bar
            }
            let paths = bars.map { $0.shownFolders.map { $0?.path } }
            #expect(paths[1] == paths[0], "\(url.path)")
            #expect(paths[1].last == url.path)
        }
    }
}
