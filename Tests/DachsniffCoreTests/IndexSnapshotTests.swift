import Testing
import Foundation
@testable import DachsniffCore

@Suite final class IndexSnapshotTests {
    private let tree: TemporaryTree
    private let file: URL
    private let info = IndexSnapshotInfo(
        lastEventID: 1234, roots: ["/r"], eventDatabaseUUIDs: ["/r": "UUID-A"],
        savedAt: Date(timeIntervalSince1970: 1_700_000_000), configurationTag: "tag"
    )

    init() throws {
        tree = try TemporaryTree("snapshot")
        file = tree.url("index.fpix")
    }

    private func sampleIndex() -> FileIndex {
        let index = makeIndex(["Docs/Report.PDF", "한글.txt".decomposedStringWithCanonicalMapping, ".hidden/xyzzy", "gone/"], size: 9)
        index.remove(index.lookup(path: "/r/gone")!)
        index.rename(index.lookup(path: "/r/Docs")!, to: "Documents")
        return index
    }

    private func validate(
        _ info: IndexSnapshotInfo,
        roots: [String] = ["/r"],
        uuids: [String: String] = ["/r": "UUID-A"],
        tag: String = "tag",
        current: UInt64 = 5000,
        now: Date = Date(timeIntervalSince1970: 1_700_000_100)
    ) throws {
        try IndexSnapshot.validate(
            info, roots: roots, eventDatabaseUUIDs: uuids, configurationTag: tag,
            currentEventID: current, maxAge: 3600, now: now
        )
    }

    @Test func roundTripsIndexAndInfo() throws {
        let original = sampleIndex()

        try IndexSnapshot.save(original, info: info, to: file)
        let (loaded, loadedInfo) = try IndexSnapshot.load(from: file)

        #expect(loadedInfo == info)
        #expect(try loaded.allPaths() == original.allPaths())
        #expect(loaded.count == original.count)
        #expect(try loaded.paths("한글").count == 1)
        #expect(try loaded.paths("xyzzy") { $0.includeHidden = false }.isEmpty)
        let report = try #require(loaded.lookup(path: "/r/Documents/Report.PDF"))
        #expect(loaded.entry(report)?.size == 9)
        // 되살린 인덱스도 계속 고칠 수 있다(빈 칸 재사용 포함).
        #expect(loaded.entry(report)?.allocatedSize == 9)
        #expect(loaded.insert(name: "after", under: loaded.lookup(path: "/r")!, isDirectory: false) != nil)
        #expect(try loaded.paths("after") == ["/r/after"])
    }

    /// 할당 크기는 논리 크기와 따로 저장된다(성긴 파일).
    @Test func roundTripsAllocatedSizeSeparately() throws {
        let index = makeIndex(["dir/"])
        let dir = try #require(index.lookup(path: "/r/dir"))
        let sparse = try #require(index.insert(
            name: "sparse.img", under: dir, isDirectory: false, size: 1 << 30, allocatedSize: 4_096
        ))

        try IndexSnapshot.save(index, info: info, to: file)
        let loaded = try IndexSnapshot.load(from: file).index

        let entry = try #require(loaded.entry(sparse))
        #expect(entry.size == 1 << 30)
        #expect(entry.allocatedSize == 4_096)
        #expect(loaded.folderSizes().size(ofFolderAt: "/r/dir") == 4_096)
    }

    @Test func writesAtomicallyWithoutLeftoverTemporaryFiles() throws {
        try IndexSnapshot.save(sampleIndex(), info: info, to: file)
        try IndexSnapshot.save(makeIndex(["only"]), info: info, to: file)

        let names = try FileManager.default.contentsOfDirectory(atPath: tree.path)
        #expect(names == ["index.fpix"])
        #expect(try IndexSnapshot.load(from: file).index.allPaths() == ["/r/only"])
    }

    @Test func acceptsMatchingInfo() throws {
        try validate(info)
    }

    // MARK: - 거부

    @Test func rejectsMissingFile() {
        #expect(throws: IndexSnapshotError.notFound) { try IndexSnapshot.load(from: self.tree.url("none")) }
    }

    @Test func rejectsWrongMagic() throws {
        try Data("NOPE and some more bytes to be long enough".utf8).write(to: file)

        #expect(throws: IndexSnapshotError.badMagic) { try IndexSnapshot.load(from: self.file) }
    }

    @Test func rejectsOtherVersion() throws {
        try IndexSnapshot.save(sampleIndex(), info: info, to: file)
        var data = try Data(contentsOf: file)
        data[4] = 99

        try data.write(to: file)

        #expect(throws: IndexSnapshotError.unsupportedVersion(99)) { try IndexSnapshot.load(from: self.file) }
    }

    @Test func rejectsFlippedByte() throws {
        try IndexSnapshot.save(sampleIndex(), info: info, to: file)
        var data = try Data(contentsOf: file)
        data[data.count - 40] ^= 0xFF

        try data.write(to: file)

        #expect(throws: IndexSnapshotError.checksumMismatch) { try IndexSnapshot.load(from: self.file) }
    }

    /// 해시를 맞춰 보기 전에 읽는 개수와 길이가 깨져도 앱이 죽지 않고 거부한다.
    @Test func rejectsAFlippedBitAnywhereWithoutCrashing() throws {
        try IndexSnapshot.save(sampleIndex(), info: info, to: file)
        let data = try Data(contentsOf: file)

        for offset in data.indices {
            var damaged = data
            damaged[offset] ^= 0x80
            try damaged.write(to: file)
            #expect(throws: IndexSnapshotError.self, "offset \(offset)") { try IndexSnapshot.load(from: self.file) }
        }
    }

    @Test func rejectsTruncatedFile() throws {
        try IndexSnapshot.save(sampleIndex(), info: info, to: file)
        let data = try Data(contentsOf: file)

        try data.prefix(data.count - 20).write(to: file)

        #expect(throws: IndexSnapshotError.truncated) { try IndexSnapshot.load(from: self.file) }
    }

    @Test func rejectsDifferentRoots() {
        #expect(throws: IndexSnapshotError.rootsMismatch) { try self.validate(self.info, roots: ["/other"]) }
    }

    @Test func rejectsChangedEventDatabase() {
        #expect(throws: IndexSnapshotError.eventDatabaseChanged) { try self.validate(self.info, uuids: ["/r": "UUID-B"]) }
        #expect(throws: IndexSnapshotError.eventDatabaseChanged) { try self.validate(self.info, uuids: [:]) }
    }

    @Test func rejectsChangedConfiguration() {
        #expect(throws: IndexSnapshotError.configurationChanged) { try self.validate(self.info, tag: "other") }
    }

    @Test func rejectsEventIDFromTheFuture() {
        #expect(throws: IndexSnapshotError.eventIDAhead) { try self.validate(self.info, current: 10) }
    }

    @Test func rejectsStaleSnapshot() {
        let later = Date(timeIntervalSince1970: 1_700_000_000 + 7200)

        #expect(throws: IndexSnapshotError.stale) { try self.validate(self.info, now: later) }
    }
}
