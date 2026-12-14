import Testing
import Foundation
@testable import DachsniffCore

@Suite struct FolderSizeChangesTests {
    @Test func recordsOnlyChangedBranchesAndHandlesMoves() throws {
        let index = makeIndex(["a/deep/file", "b/", "unrelated/"], size: 128)
        let file = try #require(index.lookup(path: "/r/a/deep/file"))
        let destination = try #require(index.lookup(path: "/r/b"))
        #expect(index.takeFolderSizeChanges() == nil)
        index.updateAttributes(file, size: 1024, modificationDate: Date())
        #expect(index.takeFolderSizeChanges() == ["/r", "/r/a", "/r/a/deep"])
        index.updateAttributes(file, size: 1024, modificationDate: Date())
        #expect(index.takeFolderSizeChanges() == [])
        index.move(file, to: destination)
        #expect(index.takeFolderSizeChanges() == ["/r", "/r/a", "/r/a/deep", "/r/b"])
        index.remove(file)
        #expect(index.takeFolderSizeChanges() == ["/r", "/r/b"])
        #expect(index.takeFolderSizeChanges() == [])
    }

    @Test func recordsEmptyFoldersAndFallsBackOnLargeBatches() throws {
        let index = makeIndex(["a/"])
        let parent = try #require(index.lookup(path: "/r/a"))
        _ = index.takeFolderSizeChanges()
        let child = try #require(index.insert(name: "empty", under: parent, isDirectory: true))
        #expect(index.takeFolderSizeChanges() == ["/r/a"])
        index.remove(child)
        #expect(index.takeFolderSizeChanges() == ["/r/a"])
        for n in 0..<1_030 {
            let folder = try #require(index.insert(name: String(n), under: parent, isDirectory: true))
            _ = index.insert(name: "test", under: folder, isDirectory: false, size: 100)
        }
        #expect(index.takeFolderSizeChanges() == nil)
        #expect(index.takeFolderSizeChanges() == [])
    }

    @Test func compactIndexKeepsGrowthBounded() throws {
        let index = FileIndex()
        let root = index.addRoot(path: "/r")
        for n in 0..<30_000 { _ = index.insert(name: "item\(n)", under: root, isDirectory: false) }
        index.compact()
        let before = index.memoryUsage
        for n in 0..<600 { _ = index.insert(name: "new\(n)", under: root, isDirectory: false, size: 1) }
        #expect(index.memoryUsage < before * 3 / 2)
        #expect(index.folderSizes().size(ofFolderAt: "/r") == 600)
        #expect(try index.search(.init(text: "new")).totalCount == 600)
    }
}
