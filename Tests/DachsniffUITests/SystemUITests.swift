import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 정보 창, 태그 패널, 설정처럼 macOS 기능과 이어지는 화면.
extension BrowsingUITests {
    private func find<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        (view as? View) ?? view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    private func labels(in view: NSView) -> [String] {
        ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(labels)
    }

    /// 태그 패널에 `text`를 입력해 둔 상태로 만든다.
    private func typeTag(_ text: String, for file: URL, in presenter: TagEditorPresenter) async throws -> (NSPanel, CustomTagStore) {
        let tags = CustomTagStore(fileURL: file.deletingLastPathComponent().appendingPathComponent("tags.json"))
        let editor = TagEditorViewController(urls: [file], center: TagCenter(customTags: tags))
        let panel = presenter.makePanel(editor, title: "태그")
        await pause(0.2)
        let field = try #require(find(NSTokenField.self, in: editor.view))
        panel.makeFirstResponder(field)
        let fieldEditor = try #require(field.currentEditor() as? NSTextView)
        fieldEditor.insertText(text, replacementRange: fieldEditor.selectedRange())
        return (panel, tags)
    }

    @Test func closingTagPanelKeepsTypedTag() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.txt")
        let presenter = TagEditorPresenter()
        let (panel, _) = try await typeTag("검토중", for: file, in: presenter)

        panel.close()

        await wait { !TagService().tags(of: file).isEmpty }
        #expect(TagService().tags(of: file).map(\.name) == ["검토중"])
    }

    @Test func escapeInTagPanelDiscardsTypedTag() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.txt")
        let presenter = TagEditorPresenter()
        let (panel, tags) = try await typeTag("실수", for: file, in: presenter)

        panel.cancelOperation(nil)

        await pause(0.2)
        #expect(TagService().tags(of: file).isEmpty)
        #expect(tags.tags.isEmpty)
    }

    /// 종료할 때처럼 창을 닫고 바로 기다려도 입력하던 설명이 디스크에 있어야 한다.
    @Test func closingInfoWindowSavesTypedComment() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.txt")
        let info = InfoWindowController(url: file)
        let content = try #require(info.window?.contentView)
        await wait { self.labels(in: content).contains(InfoText.shortSize(5)) }
        let comment = try #require(find(InfoCommentSection.self, in: content)?.documentView as? NSTextView)
        comment.string = "검토 필요"

        info.close()
        PendingMetadataWrites.wait(timeout: 5)

        #expect(try FileInfoLoader().load(file).comment == "검토 필요")
    }

    @Test func summaryKeepsSizeWhenReadAgain() async throws {
        let folder = try temporaryFolder(["a.txt", "b.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["a.txt", "b.txt"].map(folder.appendingPathComponent)
        let info = InfoSummaryWindowController(urls: files)
        defer { info.close() }
        let content = try #require(info.window?.contentView)
        await wait { self.labels(in: content).contains(InfoText.shortSize(10)) }
        try Data(count: 95).write(to: files[0])

        info.reload()

        await wait { self.labels(in: content).contains(InfoText.shortSize(100)) }
        #expect(labels(in: content).contains(InfoText.shortSize(100)))
    }

    /// Dachsniff가 기본 파일 뷰어여도 "Finder에서 보기"는 Finder로 간다. 다른 앱이 보는 전역 설정은 그대로다.
    @Test func revealGoesToFinderOnlyInThisApp() {
        let defaults = UserDefaults.standard
        let overrides = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(overrides, forName: UserDefaults.argumentDomain) }
        let global = SystemFileViewerPreferences().globalFileViewer()

        ExternalLauncher.keepFinderAsViewer()

        #expect(defaults.string(forKey: "NSFileViewer") == "com.apple.finder")
        #expect(SystemFileViewerPreferences().globalFileViewer() == global)
    }

    /// 단축키를 입력하는 동안 ⌘Q를 누르면 모든 앱의 ⌘Q를 가로채게 된다.
    @Test func globalShortcutRefusesAppMenuShortcuts() throws {
        let defaults = try #require(UserDefaults(suiteName: "dachsniff-hotkey-\(UUID().uuidString)"))
        let controller = HotKeyController(store: HotKeySettingsStore(defaults: defaults))
        let quit = try #require(KeyCombination(parsing: "⌘Q"))

        guard case .unavailable(let reason) = controller.assign(quit, to: .quickSearch) else {
            Issue.record("⌘Q를 받아들였다")
            return
        }
        #expect(reason.contains("⌘Q"))
        #expect(controller.combination(for: .quickSearch) == nil)
    }
}
