import Testing
import Foundation
@testable import DachsniffCore

@Suite final class DirectoryLoaderTests {
    private let loader = DirectoryLoader()
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dachsniff-\(UUID().uuidString)", isDirectory: true)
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

    /// 종류 이름을 항목끼리 나누어 써도 하나씩 물은 것과 같아야 한다.
    @Test func sharedKindNamesMatchEachItem() throws {
        for name in ["가", "나", "묶음.app", "점.있는.폴더"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try Data("abc".utf8).write(to: root.appendingPathComponent("확장자없음"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("링크"), withDestinationURL: root.appendingPathComponent("가"))
        for item in try loader.load(root, includeHidden: true) {
            #expect(item.kind != nil && item.kind == loader.item(at: item.url)?.kind, "\(item.name)")
        }
    }

    @Test func readsManyItemsLikeOneByOne() {
        let urls = ["file.txt", "없음", "folder", ".hidden"].map { root.appendingPathComponent($0) }
        #expect(loader.items(at: urls) == urls.compactMap(loader.item(at:)))
        #expect(loader.items(at: urls, isCancelled: { true }) == nil)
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

    /// 한 항목만 다시 읽을 때: 저장된 이름으로 물은 것만 있는 것으로 친다.
    @Test(arguments: ["file.txt", "a:b.txt", "한글 이름.txt", "Café.txt", ".hidden", "folder"])
    func readsOneItemByItsStoredName(name: String) throws {
        if name != "folder" { try Data().write(to: root.appendingPathComponent(name)) }
        let listed = try #require(try loader.load(root, includeHidden: true).first { $0.name == name })
        let item = try #require(loader.item(named: listed.url.lastPathComponent, in: root))
        #expect(item.name == name)
        #expect(ItemListDiff.key(for: item.url) == ItemListDiff.key(for: listed.url))
        #expect(loader.item(named: "missing-" + name, in: root) == nil)
    }

    @Test func nameWithOtherCaseIsNotTheItem() throws {
        guard (try? root.appendingPathComponent("FILE.txt").checkResourceIsReachable()) == true else { return }
        #expect(loader.item(named: "FILE.txt", in: root) == nil)
        #expect(loader.item(named: "file.txt", in: root) != nil)
    }

    /// 상위에 링크가 있어도 화면에 보이는 경로 아래로 항목을 만든다.
    @Test func keepsTheVisiblePathBelowALinkedParent() throws {
        try Data().write(to: root.appendingPathComponent("folder/inside.txt"))
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        for folder in [link.appendingPathComponent("folder", isDirectory: true), link] {
            let items = try loader.load(folder, includeHidden: true)
            #expect(!items.isEmpty)
            #expect(items.allSatisfy { $0.url.deletingLastPathComponent().path == folder.path }, "\(folder.path)")
        }
    }

    @Test func readsCreationDate() throws {
        let items = try loader.load(root, includeHidden: false)
        let file = try #require(items.first(where: { $0.name == "file.txt" }))
        let created = try #require(file.createdAt)

        #expect(abs(created.timeIntervalSinceNow) < 60)
    }

    /// 확장자마다 한 번만 물은 종류가 항목마다 물은 것과 같은지.
    @Test func kindMatchesPerItemLookup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kind-\(UUID().uuidString)", isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        for name in ["a.txt", "b.txt", "c.TXT", "d.jpg", "e.pdf", "f.unknownext", "g", "h.tar.gz", "i.swift", "j.swift", ".hidden.txt"] {
            try Data("x".utf8).write(to: folder.appendingPathComponent(name))
        }
        for name in ["plain", "folder.txt", "Fake.app"] {
            try files.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try files.createSymbolicLink(at: folder.appendingPathComponent("link.txt"), withDestinationURL: folder.appendingPathComponent("d.jpg"))
        let items = try DirectoryLoader().load(folder, includeHidden: true)
        #expect(items.count == 15)
        for item in items {
            let expected = try item.url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription
            #expect(item.kind == expected, "\(item.name)")
        }
    }

    @Test func throwsForMissingDirectory() {
        let missing = root.appendingPathComponent("missing", isDirectory: true)

        #expect(throws: (any Error).self) { try loader.load(missing, includeHidden: false) }
    }

    @Test func streamingStopsBetweenBatchesWithoutReturningPartialRows() throws {
        for i in 0..<300 { try Data().write(to: root.appendingPathComponent("item-\(i)")) }
        var checks = 0
        #expect(throws: CancellationError.self) {
            try loader.load(root, includeHidden: false) { checks += 1; return checks == 3 }
        }
        #expect(checks == 3)
        #expect(try loader.load(root, includeHidden: false).count == 302)
    }

    @Test func listsOnlyOneLevelAndKeepsSymlinkPath() throws {
        let child = root.appendingPathComponent("folder")
        let link = root.appendingPathComponent("link", isDirectory: true)
        try Data().write(to: child.appendingPathComponent("nested.txt"))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: child)
        let items = try loader.load(root, includeHidden: false)
        #expect(items.count == 3)
        let linked = try loader.load(link, includeHidden: false)
        #expect(linked.map(\.url.path) == [link.appendingPathComponent("nested.txt").path])
    }
}
