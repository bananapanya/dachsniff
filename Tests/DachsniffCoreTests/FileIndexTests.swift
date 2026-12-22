import Testing
import Foundation
@testable import DachsniffCore

@Suite struct FileIndexTests {
    @Test func reconstructsPathsFromParentLinks() throws {
        let index = makeIndex(["a/b/c.txt", "a/d/", "e.md"])

        let id = try #require(index.lookup(path: "/r/a/b/c.txt"))
        #expect(index.path(of: id) == "/r/a/b/c.txt")
        #expect(index.entry(id)?.name == "c.txt")
        #expect(index.entry(id)?.isDirectory == false)
        #expect(index.entry(try #require(index.lookup(path: "/r/a/d")))?.isDirectory == true)
        #expect(index.count == 5)
        #expect(try index.allPaths() == ["/r/a", "/r/a/b", "/r/a/b/c.txt", "/r/a/d", "/r/e.md"])
    }

    @Test func rootAtSlashDoesNotDoubleSlashes() throws {
        let index = makeIndex(root: "/", ["Users/x.txt"])

        #expect(try index.allPaths() == ["/Users", "/Users/x.txt"])
        #expect(index.lookup(path: "/Users/x.txt") != nil)
    }

    @Test func lookupFindsDeepestRootAndIgnoresTrailingSlash() throws {
        let index = makeIndex(root: "/r", ["a/"])
        let inner = index.addRoot(path: "/r/a/inner")
        index.insert(name: "f", under: inner, isDirectory: false)

        #expect(index.lookup(path: "/r/a/inner/f") != nil)
        #expect(index.lookup(path: "/r/a/") == index.lookup(path: "/r/a"))
        #expect(index.lookup(path: "/elsewhere/a") == nil)
        #expect(index.addRoot(path: "/r/a/inner/") == inner)
    }

    @Test func lookupMatchesNFDNameWithNFCPath() throws {
        let decomposed = "한글.txt".decomposedStringWithCanonicalMapping
        let index = makeIndex([decomposed])

        let id = try #require(index.lookup(path: "/r/" + "한글.txt".precomposedStringWithCanonicalMapping))
        #expect(index.entry(id)?.name == decomposed)
    }

    @Test func removeDeletesWholeSubtreeAndReusesSlots() throws {
        let index = makeIndex(["a/b/c.txt", "a/b/d.txt", "keep.txt"])
        let a = try #require(index.lookup(path: "/r/a"))

        index.remove(a)

        #expect(try index.allPaths() == ["/r/keep.txt"])
        #expect(index.count == 1)
        #expect(index.lookup(path: "/r/a/b") == nil)
        let reused = try #require(index.insert(name: "new", under: index.lookup(path: "/r")!, isDirectory: false))
        #expect(reused < 6)
        #expect(index.path(of: reused) == "/r/new")
    }

    /// 첫 자식, 가운데 폴더, 마지막 자식을 함께 지워도 남은 형제의 연결과 상위 폴더의 크기가 맞아야 한다.
    @Test func removingSeveralChildrenKeepsTheOthersLinkedAndCounted() throws {
        let index = makeIndex(["a.txt", "b/x/y.txt", "c.txt", "d/z.txt", "e.txt"], size: 10)
        let root = try #require(index.lookup(path: "/r"))
        let doomed = try ["a.txt", "b", "e.txt"].map { try #require(index.lookup(path: "/r/" + $0)) }

        index.write { $0.removeChildren(Set(doomed), of: root) }

        #expect(try index.allPaths() == ["/r/c.txt", "/r/d", "/r/d/z.txt"])
        #expect(index.count == 3)
        #expect(index.folderSizes().size(ofFolderAt: "/r") == 20)
        index.write { $0.removeChildren(Set($0.children(of: root)), of: root) }
        #expect(index.count == 0)
        #expect(index.folderSizes().size(ofFolderAt: "/r") == 0)
        index.insert(name: "new.txt", under: root, isDirectory: false)
        #expect(try index.allPaths() == ["/r/new.txt"])
    }

    @Test func renameChangesNameAndKeepsChildren() throws {
        let index = makeIndex(["old/child.txt"])
        let old = try #require(index.lookup(path: "/r/old"))

        index.rename(old, to: "새이름")

        #expect(try index.allPaths() == ["/r/새이름", "/r/새이름/child.txt"])
        #expect(index.garbageBytes == 3)
    }

    @Test func moveCarriesSubtreeAndUpdatesDepthAndHidden() throws {
        let index = makeIndex(["src/deep/file.txt", ".hidden/", "dst/"])
        let src = try #require(index.lookup(path: "/r/src"))
        let hidden = try #require(index.lookup(path: "/r/.hidden"))

        index.move(src, to: hidden, newName: "moved")

        #expect(try index.allPaths().contains("/r/.hidden/moved/deep/file.txt"))
        let file = try #require(index.lookup(path: "/r/.hidden/moved/deep/file.txt"))
        #expect(index.entry(file)?.isHidden == true)
        #expect(try index.paths("file") { $0.includeHidden = false }.isEmpty)

        index.move(src, to: index.lookup(path: "/r/dst")!)
        #expect(index.entry(file)?.isHidden == false)
        #expect(index.path(of: file) == "/r/dst/moved/deep/file.txt")
    }

    @Test func moveIntoOwnSubtreeIsIgnored() throws {
        let index = makeIndex(["a/b/"])
        let a = try #require(index.lookup(path: "/r/a"))
        let b = try #require(index.lookup(path: "/r/a/b"))

        index.move(a, to: b)

        #expect(index.path(of: b) == "/r/a/b")
    }

    @Test func insertRejectsFileParent() throws {
        let index = makeIndex(["file.txt"])
        let file = try #require(index.lookup(path: "/r/file.txt"))

        #expect(index.insert(name: "x", under: file, isDirectory: false) == nil)
    }

    @Test func compactKeepsNamesAndDropsGarbage() throws {
        let index = makeIndex(["Alpha.TXT", "beta/"])
        let alpha = try #require(index.lookup(path: "/r/Alpha.TXT"))
        index.rename(alpha, to: "Gamma.TXT")
        #expect(index.garbageBytes > 0)

        index.compact()

        #expect(index.garbageBytes == 0)
        #expect(try index.allPaths() == ["/r/Gamma.TXT", "/r/beta"])
        #expect(try index.paths("gamma") == ["/r/Gamma.TXT"])
    }

    @Test func updateAttributesChangesSizeAndDate() throws {
        let index = makeIndex(["f.bin"])
        let id = try #require(index.lookup(path: "/r/f.bin"))
        let date = Date(timeIntervalSince1970: 1_700_000_000)

        index.updateAttributes(id, size: 42, modificationDate: date)

        #expect(index.entry(id)?.size == 42)
        #expect(index.entry(id)?.allocatedSize == 42)
        #expect(index.entry(id)?.modificationDate == date)

        index.updateAttributes(id, size: 1 << 30, allocatedSize: 4_096, modificationDate: date)
        #expect(index.entry(id)?.size == 1 << 30)
        #expect(index.entry(id)?.allocatedSize == 4_096)
    }

    @Test func changeCountGrowsOnWrites() {
        let index = makeIndex([])
        let before = index.changeCount

        index.insert(name: "x", under: index.lookup(path: "/r")!, isDirectory: false)

        #expect(index.changeCount > before)
    }
}
