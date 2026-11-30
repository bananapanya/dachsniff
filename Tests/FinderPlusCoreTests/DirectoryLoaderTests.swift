import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class DirectoryLoaderTests {
    private let loader = DirectoryLoader()
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("folder", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Data("abc".utf8).write(to: root.appendingPathComponent("file.txt"))
        try Data().write(to: root.appendingPathComponent(".hidden"))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func skipsHiddenFilesByDefault() throws {
        let names = try loader.load(root, includeHidden: false).map(\.name).sorted()

        #expect(names == ["file.txt", "folder"])
    }

    @Test func includesHiddenFilesWhenRequested() throws {
        let names = try loader.load(root, includeHidden: true).map(\.name).sorted()

        #expect(names == [".hidden", "file.txt", "folder"])
    }

    @Test func readsFileAndFolderAttributes() throws {
        let items = try loader.load(root, includeHidden: false)
        let file = try #require(items.first(where: { $0.name == "file.txt" }))
        let folder = try #require(items.first(where: { $0.name == "folder" }))

        #expect(file.size == 3)
        #expect(!file.isBrowsable)
        #expect(folder.size == nil)
        #expect(folder.isBrowsable)
    }

    @Test func readsCreationDate() throws {
        let items = try loader.load(root, includeHidden: false)
        let file = try #require(items.first(where: { $0.name == "file.txt" }))
        let created = try #require(file.createdAt)

        #expect(abs(created.timeIntervalSinceNow) < 60)
    }

    @Test func throwsForMissingDirectory() {
        let missing = root.appendingPathComponent("missing", isDirectory: true)

        #expect(throws: (any Error).self) { try loader.load(missing, includeHidden: false) }
    }
}
