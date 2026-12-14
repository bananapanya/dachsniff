import Foundation
import Testing
@testable import DachsniffCore

/// 영구 삭제와 비우기는 임시 디렉터리로만 검사한다.
@Suite struct TrashCatalogTests {
    @Test func persistAndRestoreByIdentity() async throws {
        let suite = "tests.trash.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let box = try FileOperationSandbox()
        let root = try box.folder("trash")
        let url = try box.file("trash/renamed.txt", "원본")
        let original = box.url("original.txt")
        let record = FileOperationRecord(kind: .moveToTrash, effects: [.trashed(original: original, trashURL: url)],
                                         identities: [FileItemIdentity(url)])
        TrashCatalog(defaults: defaults).record(record)
        let reloaded = TrashCatalog(defaults: defaults)
        let entry = try #require(reloaded.read(roots: [root]).items.first)
        #expect(entry.originalURL == original)
        let result = await box.run(.restoreFromTrash([TrashedItem(entry: entry, destination: original)]))
        reloaded.record(result.record)
        #expect(result.failures.isEmpty)
        #expect(box.read("original.txt") == "원본")
        try FileManager.default.moveItem(at: original, to: url)
        #expect(reloaded.read(roots: [root]).items.first?.originalURL == nil)
    }

    @Test func deletingSelectionKeepsUnlistedItemsAndLinkTarget() async throws {
        let suite = "tests.trash.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let box = try FileOperationSandbox()
        let root = try box.folder("trash")
        let target = try box.file("target")
        try box.file("trash/folder/file")
        try box.file("trash/.DS_Store")
        try FileManager.default.createSymbolicLink(at: box.url("trash/link"), withDestinationURL: target)
        let entries = TrashCatalog(defaults: defaults).read(roots: [root, root]).items
        try #require(entries.count == 2)
        try box.file("trash/later")
        let result = await box.run(.deleteTrash(entries))
        #expect(result.failures.isEmpty)
        #expect(!result.record.isUndoable)
        #expect(box.exists("target"))
        #expect(box.names(in: "trash") == [".DS_Store", "later"])
    }

    @Test func replacementCannotBeDeletedOrRestored() async throws {
        let suite = "tests.trash.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let box = try FileOperationSandbox()
        let root = try box.folder("trash")
        let url = try box.file("trash/item")
        let entry = try #require(TrashCatalog(defaults: defaults).read(roots: [root]).items.first)
        try FileManager.default.moveItem(at: url, to: box.url("saved"))
        try box.file("trash/item", "교체됨")
        let restore = await box.run(.restoreFromTrash([TrashedItem(entry: entry, destination: box.url("dest"))]))
        let deletion = await box.run(.deleteTrash([entry]))
        #expect(restore.failures.map(\.kind) == [.itemChanged])
        #expect(deletion.failures.map(\.kind) == [.itemChanged])
        #expect(deletion.retry == nil)
        #expect(box.read("trash/item") == "교체됨")
        #expect(!box.exists("dest"))
    }
}
