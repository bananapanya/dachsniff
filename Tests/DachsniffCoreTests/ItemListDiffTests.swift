import Testing
import Foundation
@testable import DachsniffCore

@Suite struct ItemListDiffTests {
    private let folder = URL(fileURLWithPath: "/tmp/live", isDirectory: true)

    private func item(_ name: String, size: Int64? = 1, directory: Bool = false) -> FileItem {
        FileItem(url: folder.appendingPathComponent(name), name: name, isDirectory: directory, size: size)
    }

    // MARK: - ItemListDiff

    @Test func sameListsAreEmpty() {
        let items = [item("a"), item("b")]
        let diff = ItemListDiff.between(items, items.reversed())

        #expect(diff.isEmpty)
        #expect(!diff.changesMembership)
    }

    @Test func findsInsertedRemovedAndUpdated() {
        let old = [item("a"), item("b"), item("c")]
        let new = [item("a"), item("c", size: 9), item("d")]
        let diff = ItemListDiff.between(old, new)

        #expect(diff.removedKeys == [ItemListDiff.key(for: folder.appendingPathComponent("b"))])
        #expect(diff.inserted.map(\.name) == ["d"])
        #expect(diff.updated.map(\.name) == ["c"])
        #expect(diff.changesMembership)
    }

    @Test func attributeOnlyChangeKeepsMembership() {
        let diff = ItemListDiff.between([item("a")], [item("a", size: 2)])

        #expect(!diff.isEmpty)
        #expect(!diff.changesMembership)
    }

    @Test func keyIgnoresNormalizationAndTrailingSlash() {
        let nfd = folder.appendingPathComponent("한글".decomposedStringWithCanonicalMapping)
        let nfc = URL(fileURLWithPath: folder.path + "/" + "한글".precomposedStringWithCanonicalMapping + "/")

        #expect(ItemListDiff.key(for: nfd) == ItemListDiff.key(for: nfc))
    }

    /// 빠른 길(표준화 생략)이 표준화한 결과와 같은지.
    @Test(arguments: [
        "/", "/a", "/a/b.txt", "/a/", "/a//b", "//a", "/a/./b", "/a/../b", "/a/b/.", "/a/b/..", "/.hidden/x", "/a/..b/c", "/a/b..",
        "/a/.../b", "/private/tmp/x", "/private/var/../tmp/x", "/tmp/없는 파일.txt", "/a/한글.txt",
    ]) func keyMatchesFullStandardization(_ path: String) {
        for form in [path.precomposedStringWithCanonicalMapping, path.decomposedStringWithCanonicalMapping] {
            for directory in [false, true] {
                let url = URL(fileURLWithPath: form, isDirectory: directory)
                #expect(ItemListDiff.key(for: url) == ItemListDiff.normalizedPath(url.standardizedFileURL.path))
            }
        }
        #expect(!ItemListDiff.isStandard("a/b"))
        #expect(!ItemListDiff.isStandard("/a/./b"))
        #expect(ItemListDiff.isStandard("/.hidden/..b/..."))
    }

    @Test func keyMatchesPrivateAliasesEvenForMissingFiles() {
        let missing = "/var/folders/dachsniff-\(UUID().uuidString)/지워짐.txt"

        #expect(ItemListDiff.key(for: URL(fileURLWithPath: "/private" + missing)) == ItemListDiff.key(for: URL(fileURLWithPath: missing)))
        #expect(ItemListDiff.key(for: URL(fileURLWithPath: "/private/tmp")) == "/tmp")
        #expect(ItemListDiff.key(for: URL(fileURLWithPath: "/private/variable/x")) == "/private/variable/x")
    }

    // MARK: - ItemListPatch

    @Test func planPatchesFewNamesAndReloadsOtherwise() {
        #expect(ItemListPatch.plan(changedNames: ["a"], directoryChanged: false) == .patch(["a"]))
        #expect(ItemListPatch.plan(changedNames: ["a"], directoryChanged: true) == .reload)
        #expect(ItemListPatch.plan(changedNames: [], directoryChanged: false) == .reload)
        #expect(ItemListPatch.plan(changedNames: ["a", "b", "c"], directoryChanged: false, limit: 2) == .reload)
    }

    @Test func patchReplacesAddsAndRemovesOnlyNamedItems() {
        let items = [item("a"), item("b"), item("c")]
        let disk: [String: FileItem] = ["b": item("b", size: 5), "new": item("new")]
        let patched = ItemListPatch.applying(["b", "c", "new"], to: items, in: folder) { url in
            disk[url.lastPathComponent]
        }

        #expect(patched.map(\.name).sorted() == ["a", "b", "new"])
        #expect(patched.first { $0.name == "b" }?.size == 5)
    }

    @Test func patchMatchesDecomposedNames() {
        let name = "보고서.txt"
        let items = [item(name.precomposedStringWithCanonicalMapping)]
        let patched = ItemListPatch.applying([name.decomposedStringWithCanonicalMapping], to: items, in: folder) { _ in nil }

        #expect(patched.isEmpty)
    }

    // MARK: - RowChanges

    @Test func rowChangesForInsertAndRemove() throws {
        let result = try #require(RowChanges.between(old: ["a", "b", "c"], new: ["a", "c", "d", "e"]))

        #expect(result.removed == IndexSet([1]))
        #expect(result.inserted == IndexSet([2, 3]))
    }

    @Test func rowChangesRefuseReorder() {
        #expect(RowChanges.between(old: ["a", "b"], new: ["b", "a"]) == nil)
        #expect(RowChanges.between(old: ["a", "b", "c"], new: ["c", "x", "a"]) == nil)
    }

    @Test func rowChangesForIdenticalListsAreEmpty() throws {
        let result = try #require(RowChanges.between(old: ["a", "b"], new: ["a", "b"]))

        #expect(result.removed.isEmpty)
        #expect(result.inserted.isEmpty)
    }
}
