import Foundation
import Testing
@testable import DachsniffCore

@Suite struct BrowserOperationTests {
    @Test func previewKeepsExtensionsAndUsesSelectionOrder() throws {
        var rule = BatchRename()
        rule.find = "사진"
        rule.replacement = "작품"
        rule.prefix = "봄-"
        rule.suffix = "-수정"
        rule.start = 3
        rule.date = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 20))
        let items = ["사진.png", "사진.모음", ".사진"].map {
            FileItem(url: URL(fileURLWithPath: "/" + $0), name: $0, isDirectory: $0 == "사진.모음")
        }
        #expect(rule.preview(items).map(\.name) == [
            "봄-작품-수정_2026-03-20_003.png", "봄-작품.모음-수정_2026-03-20_004", "봄-.작품-수정_2026-03-20_005"
        ])
    }

    @Test func renameIsOneUndoAndRedo() async throws {
        let box = try FileOperationSandbox()
        let a = try box.file("a", "A")
        let b = try box.file("b", "B")
        let result = await box.run(.batchRename([.init(url: a, name: "first"), .init(url: b, name: "second")]))
        #expect(result.failures.isEmpty)
        #expect(box.read("first") == "A")
        #expect(box.read("second") == "B")
        let undo = try #require(await box.undo())
        #expect(undo.failures.isEmpty)
        #expect(box.names() == ["a", "b"])
        let redo = try #require(await box.redo())
        #expect(redo.failures.isEmpty)
        #expect(box.names() == ["first", "second"])
    }

    @Test(arguments: ["first", "taken", "..", "invalid/name", ""])
    func validateWholeBatchBeforeWriting(_ name: String) async throws {
        let box = try FileOperationSandbox()
        let a = try box.file("a")
        let b = try box.file("b")
        try box.file("taken", "유지")
        let result = await box.run(.batchRename([.init(url: a, name: "first"), .init(url: b, name: name)]))
        #expect(!result.failures.isEmpty)
        #expect(result.record.effects.isEmpty)
        #expect(box.names() == ["a", "b", "taken"])
        #expect(box.read("taken") == "유지")
    }

    @Test func parentAndChildCannotBeRenamedTogether() async throws {
        let box = try FileOperationSandbox()
        let parent = try box.folder("parent")
        let child = try box.file("parent/child")
        let result = await box.run(.batchRename([.init(url: parent, name: "other"), .init(url: child, name: "x")]))
        #expect(!result.failures.isEmpty)
        #expect(box.exists("parent/child"))
    }

    @Test func groupUndoRedo() async throws {
        let box = try FileOperationSandbox()
        let a = try box.file("a")
        let b = try box.folder("b")
        try box.file("b/nested")
        let result = await box.run(.group([a, b], in: box.root, name: "group"))
        #expect(result.failures.isEmpty)
        #expect(result.resultURLs.map(\.lastPathComponent) == ["group"])
        #expect(box.exists("group/b/nested"))
        let undo = try #require(await box.undo())
        #expect(undo.failures.isEmpty)
        #expect(box.names() == ["a", "b"])
        let redo = try #require(await box.redo())
        #expect(redo.failures.isEmpty)
        #expect(box.names(in: "group") == ["a", "b"])
    }

    @Test func groupUndoNeverRemovesNewContents() async throws {
        let box = try FileOperationSandbox()
        let file = try box.file("a")
        _ = await box.run(.group([file], in: box.root, name: "group"))
        try box.file("group/new", "보존")
        let result = try #require(await box.undo())
        #expect(!result.failures.isEmpty)
        #expect(box.exists("a"))
        #expect(box.read("group/new") == "보존")
    }

    @Test func blankFileAndTemplateNeverOverwrite() async throws {
        let box = try FileOperationSandbox()
        let original = try box.file("template.md", "# 제목")
        let made = await box.run(.newFile(in: box.root, name: "new.md", template: original))
        #expect(made.failures.isEmpty)
        #expect(box.read("new.md") == "# 제목")
        let duplicate = await box.run(.newFile(in: box.root, name: "new.md", template: nil))
        #expect(!duplicate.failures.isEmpty)
        #expect(box.read("new.md") == "# 제목")
        let blank = await box.run(.newFile(in: box.root, name: "blank.txt", template: nil))
        #expect(blank.failures.isEmpty)
        #expect(box.read("blank.txt") == "")
        let invalid = await box.run(.newFile(in: box.root, name: "a/b", template: nil))
        #expect(!invalid.failures.isEmpty)
        #expect(!box.exists("a/b"))
    }

    @Test func extractionUsesFreshNamesAndCanCreateFolder() async throws {
        let box = try FileOperationSandbox()
        let original = try box.file("한글.txt", "원본")
        let compressed = await box.run(.compress([original]))
        let zip = try #require(compressed.resultURLs.first)
        try box.file("한글.txt", "새 내용")
        let here = await box.run(.extract(zip, into: box.root, newFolder: false))
        #expect(here.failures.isEmpty)
        #expect(box.read("한글.txt") == "새 내용")
        let copy = try #require(here.resultURLs.first)
        #expect(box.read(copy.lastPathComponent) == "원본")
        let other = try box.folder("dest")
        let nested = await box.run(.extract(zip, into: other, newFolder: true))
        #expect(nested.failures.isEmpty)
        let folder = try #require(nested.resultURLs.first)
        #expect(box.read("dest/\(folder.lastPathComponent)/한글.txt") == "원본")
        #expect(box.leftovers(in: "dest").isEmpty)
        #expect(box.leftovers().isEmpty)
    }

    @Test func downloadedArchivePreservesQuarantineOnNestedFiles() async throws {
        let box = try FileOperationSandbox()
        try box.file("input/nested.txt")
        let compressed = await box.run(.compress([box.url("input")]))
        let zip = try #require(compressed.resultURLs.first)
        let attribute = "com.apple.quarantine"
        let stamp = Data("0081;00000001;Dachsniff;\(UUID())".utf8)
        try ExtendedAttributes.write(stamp, name: attribute, at: zip)
        let dest = try box.folder("dest")
        let result = await box.run(.extract(zip, into: dest, newFolder: false))
        #expect(result.failures.isEmpty)
        #expect(ExtendedAttributes.read(attribute, at: box.url("dest/input/nested.txt")) == stamp)
    }

    @Test func damagedArchiveCleansStaging() async throws {
        let box = try FileOperationSandbox()
        let zip = try box.file("broken.zip", "bad")
        let result = await box.run(.extract(zip, into: box.root, newFolder: true))
        #expect(!result.failures.isEmpty)
        #expect(box.names() == ["broken.zip"])
    }
}
