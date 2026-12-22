import Foundation
import Testing
@testable import DachsniffCore

/// 영구 삭제와 비우기는 임시 디렉터리로만 검사한다.
@Suite struct TrashCatalogTests {
    @Test func persistAndRestoreByIdentity() async throws {
        let scratch = ScratchDefaults()
        defer { withExtendedLifetime(scratch) {} }
        let defaults = scratch.defaults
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

    /// 디스크 번호는 재부팅하거나 디스크를 다시 연결하면 달라질 수 있다.
    @Test func originSurvivesAChangedDeviceNumber() throws {
        let scratch = ScratchDefaults()
        defer { withExtendedLifetime(scratch) {} }
        let box = try FileOperationSandbox()
        let root = try box.folder("trash")
        let url = try box.file("trash/a.txt")
        var info = try #require(FileSystemPrimitives.lstatInfo(url))
        info.st_dev += 1
        let catalog = TrashCatalog(defaults: scratch.defaults)
        catalog.record(FileOperationRecord(
            kind: .moveToTrash, effects: [.trashed(original: box.url("a.txt"), trashURL: url)], identities: [FileItemIdentity(info)]))
        #expect(catalog.read(roots: [root]).items.first?.originalURL == box.url("a.txt"))
    }

    @Test func forgetsItemsThatLeftTheTrashButKeepsUnreachableOnes() throws {
        let scratch = ScratchDefaults()
        defer { withExtendedLifetime(scratch) {} }
        let box = try FileOperationSandbox()
        let root = try box.folder("trash")
        let kept = try box.file("trash/남음.txt")
        let identity = try #require(FileItemIdentity(kept))
        let catalog = TrashCatalog(defaults: scratch.defaults)
        func record(_ urls: [URL]) {
            catalog.record(FileOperationRecord(
                kind: .moveToTrash, effects: urls.map { .trashed(original: box.url($0.lastPathComponent), trashURL: $0) },
                identities: urls.map { _ in identity }))
        }
        // 연결이 끊긴 디스크의 휴지통과, Finder에서 비운 항목들.
        let unplugged = box.url("없는 디스크/.Trashes/501/외장.txt")
        record([kept, unplugged])
        record((0..<500).map { box.url("trash/비운 것 \($0).txt") })
        #expect(catalog.recordedPaths == [ItemListDiff.key(for: kept), ItemListDiff.key(for: unplugged)])
        #expect(catalog.read(roots: [root]).items.first?.originalURL == box.url("남음.txt"))
    }

    /// 휴지통이 응답 없는 디스크에 있으면 사라진 항목을 확인하는 일이 끝나지 않는다. 그때 앱을 끝내도 기다리는 시간에
    /// 한도가 있고, 방금 지운 항목의 원래 위치는 이미 저장되어 있다.
    @Test func quittingDoesNotWaitForTheDiskCheck() throws {
        let scratch = ScratchDefaults()
        defer { withExtendedLifetime(scratch) {} }
        let box = try FileOperationSandbox()
        let identity = try #require(FileItemIdentity(try box.file("trash/a.txt")))
        let defaults = try #require(StallingDefaults(suiteName: scratch.suite))
        let catalog = TrashCatalog(defaults: defaults)
        let gone = (0..<250).map { box.url("trash/비운 것 \($0).txt") }
        catalog.record(FileOperationRecord(
            kind: .moveToTrash, effects: gone.map { .trashed(original: box.url("원래.txt"), trashURL: $0) },
            identities: gone.map { _ in identity }))
        #expect(defaults.saved.wait(timeout: .now() + 10) == .success)

        let started = ContinuousClock.now
        TrashCatalog.flush(timeout: 0.1)
        #expect(ContinuousClock.now - started < .seconds(5))
        let stored = try JSONSerialization.jsonObject(with: try #require(defaults.data(forKey: "trashOrigins.v1")))
        #expect((stored as? [String: Any])?.count == gone.count)

        defaults.proceed.signal()
        #expect(catalog.recordedPaths.isEmpty)
    }

    /// 처음 저장한 뒤 `proceed`를 알릴 때까지 멈춰 있는 설정 저장소.
    private final class StallingDefaults: UserDefaults {
        let saved = DispatchSemaphore(value: 0)
        let proceed = DispatchSemaphore(value: 0)
        private var hasStalled = false

        override func set(_ value: Any?, forKey defaultName: String) {
            super.set(value, forKey: defaultName)
            guard !hasStalled else { return }
            hasStalled = true
            saved.signal()
            _ = proceed.wait(timeout: .now() + 20)
        }
    }

    @Test func deletingSelectionKeepsUnlistedItemsAndLinkTarget() async throws {
        let scratch = ScratchDefaults()
        defer { withExtendedLifetime(scratch) {} }
        let defaults = scratch.defaults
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
        let scratch = ScratchDefaults()
        defer { withExtendedLifetime(scratch) {} }
        let defaults = scratch.defaults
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
