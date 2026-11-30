import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct PaneSearchRequestTests {
    private let folder = URL(fileURLWithPath: "/tmp/검색", isDirectory: true)

    @Test func emptyOrWildcardOnlyTextIsEmpty() {
        #expect(PaneSearchRequest(text: "  ", scope: .folder(folder), includesContent: false).isEmpty)
        #expect(PaneSearchRequest(text: "*", scope: .thisMac, includesContent: true).isEmpty)
        #expect(!PaneSearchRequest(text: "보고서", scope: .thisMac, includesContent: false).isEmpty)
    }

    @Test func indexIsUsedOnlyForNameSearchInFolder() {
        #expect(PaneSearchRequest(text: "보고서", scope: .folder(folder), includesContent: false).usesIndex)
        #expect(!PaneSearchRequest(text: "보고서", scope: .folder(folder), includesContent: true).usesIndex)
        #expect(!PaneSearchRequest(text: "보고서", scope: .thisMac, includesContent: false).usesIndex)
        #expect(!PaneSearchRequest(text: "", scope: .folder(folder), includesContent: false).usesIndex)
    }

    @Test func wildcardsAreLeftToSpotlight() {
        #expect(!PaneSearchRequest(text: "*.pdf", scope: .folder(folder), includesContent: false).usesIndex)
        #expect(!PaneSearchRequest(text: "보고서 초안?", scope: .folder(folder), includesContent: false).usesIndex)
    }

    @Test func indexQueryIsScopedAndUnquoted() throws {
        let request = PaneSearchRequest(text: #" "회의 자료"  2024 "#, scope: .folder(folder), includesContent: false)
        let query = try #require(request.indexQuery(canonicalFolder: "/private/tmp/검색", includeHidden: false, limit: 500))
        #expect(query.text == "회의 자료 2024")
        #expect(query.underPath == "/private/tmp/검색")
        #expect(query.includeHidden == false)
        #expect(query.limit == 500)
        #expect(query.offset == 0)
        #expect(PaneSearchRequest(text: "a", scope: .thisMac, includesContent: false)
            .indexQuery(canonicalFolder: "/", includeHidden: true, limit: 10) == nil)
    }
}

@Suite struct SearchResultSetTests {
    private func item(_ path: String, hidden: Bool = false) -> FileItem {
        FileItem(url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent, isDirectory: false, isHidden: hidden)
    }

    @Test func mergeDeduplicatesByPath() {
        var set = SearchResultSet(limit: 10)
        let first = set.merge([item("/a/보고서.txt"), item("/a/b/보고서 초안.txt")])
        let second = set.merge([item("/a/보고서.txt"), item("/a/b/../보고서.txt"), item("/a/c.txt")])
        #expect(first.count == 2)
        #expect(second.map(\.name) == ["c.txt"])
        #expect(set.count == 3)
        #expect(set.contains(URL(fileURLWithPath: "/a/b/보고서 초안.txt")))
    }

    @Test func limitCapsAndUserResultsIgnoreIt() {
        var set = SearchResultSet(limit: 2)
        set.merge([item("/1"), item("/2"), item("/3")])
        #expect(set.count == 2)
        #expect(set.isCapped)
        set.merge([item("/4")], ignoringLimit: true)
        #expect(set.count == 3)
    }

    @Test func hiddenItemsAreDroppedUnlessIncluded() {
        var set = SearchResultSet(limit: 10)
        set.merge([item("/a/.비밀", hidden: true), item("/a/보임")], includeHidden: false)
        #expect(set.items.map(\.name) == ["보임"])
        set.merge([item("/a/.비밀", hidden: true)], includeHidden: true)
        #expect(set.count == 2)
        set.removeHidden()
        #expect(set.items.map(\.name) == ["보임"])
    }

    @Test func removeDropsVanishedItems() {
        var set = SearchResultSet(limit: 10)
        set.merge([item("/a/1"), item("/a/2"), item("/a/3")])
        #expect(set.remove([URL(fileURLWithPath: "/a/2"), URL(fileURLWithPath: "/없음")]) == 1)
        #expect(set.items.map(\.name) == ["1", "3"])
        // 지운 항목은 다시 들어올 수 있다.
        #expect(set.merge([item("/a/2")]).count == 1)
    }
}

@Suite struct PaneSearchStatusTextTests {
    @Test func summaryReflectsProgress() {
        #expect(PaneSearchStatusText.summary(count: 3, isSearching: true, isCapped: false) == "검색 중… 3개")
        #expect(PaneSearchStatusText.summary(count: 0, isSearching: false, isCapped: false) == "찾은 항목 없음")
        #expect(PaneSearchStatusText.summary(count: 12, isSearching: false, isCapped: false) == "12개 찾음")
        #expect(PaneSearchStatusText.summary(count: 5000, isSearching: false, isCapped: true).hasPrefix("5000개 찾음 · 더 있을 수 있음"))
    }

    @Test func selectionAddsLocationOrCount() {
        #expect(PaneSearchStatusText.withSelection("3개 찾음", selectedCount: 0, location: "x") == "3개 찾음")
        #expect(PaneSearchStatusText.withSelection("3개 찾음", selectedCount: 1, location: "검색/자료") == "3개 찾음 · 위치: 검색/자료")
        #expect(PaneSearchStatusText.withSelection("3개 찾음", selectedCount: 2, location: nil) == "3개 찾음 · 2개 선택")
    }

    @Test func locationIsRelativeToScopeThenHome() {
        let bases = ["/var/folders/x/검색", "/private/var/folders/x/검색"]
        #expect(PaneSearchStatusText.location(ofParent: "/private/var/folders/x/검색/프로젝트/자료", basePaths: bases, home: "/Users/me")
            == "검색/프로젝트/자료")
        #expect(PaneSearchStatusText.location(ofParent: "/var/folders/x/검색/", basePaths: bases, home: "/Users/me") == "검색")
        // 이름만 같은 옆 폴더는 범위 밖이다.
        #expect(PaneSearchStatusText.location(ofParent: "/var/folders/x/검색2", basePaths: bases, home: "/Users/me")
            == "/var/folders/x/검색2")
        #expect(PaneSearchStatusText.location(ofParent: "/Users/me/문서", basePaths: [], home: "/Users/me") == "~/문서")
        #expect(PaneSearchStatusText.location(ofParent: "/Users/me", basePaths: [], home: "/Users/me/") == "~")
        #expect(PaneSearchStatusText.location(ofParent: "/Applications", basePaths: [], home: "/Users/me") == "/Applications")
    }
}

@Suite final class DirectoryLoaderItemTests {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("finderplus-item-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("폴더"), withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: root.appendingPathComponent("보고서.txt"))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func readsOneItem() throws {
        let loader = DirectoryLoader()
        let file = try #require(loader.item(at: root.appendingPathComponent("보고서.txt")))
        #expect(file.name == "보고서.txt")
        #expect(file.size == 3)
        #expect(!file.isDirectory)
        let folder = try #require(loader.item(at: root.appendingPathComponent("폴더")))
        #expect(folder.isBrowsable)
        #expect(loader.item(at: root.appendingPathComponent("없음.txt")) == nil)
    }
}

@Suite final class SearchResultSetFileSystemTests {
    /// `standardizedFileURL`은 파일이 있을 때만 `/private`를 뗀다. 지운 뒤에도 같은 키로 빠져야 한다.
    @Test func removesItemAfterItIsDeletedUnderPrivatePath() throws {
        let base = URL(fileURLWithPath: "/private" + FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path)
        let url = base.appendingPathComponent("finderplus-key-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: url)
        var set = SearchResultSet(limit: 10)
        set.merge([FileItem(url: url, name: url.lastPathComponent, isDirectory: false)])
        try FileManager.default.removeItem(at: url)
        #expect(set.remove([url]) == 1)
        #expect(set.count == 0)
    }
}
