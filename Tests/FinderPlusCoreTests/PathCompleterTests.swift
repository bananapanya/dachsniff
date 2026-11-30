import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct PathCompleterTests {
    private func dir(_ name: String) -> DirectoryChild { DirectoryChild(name: name, isDirectory: true) }
    private func file(_ name: String) -> DirectoryChild { DirectoryChild(name: name, isDirectory: false) }

    private func completer(_ tree: [String: [DirectoryChild]], home: String = "/Users/me") -> PathCompleter {
        PathCompleter(homeDirectory: home) { path in
            let key = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
            return tree[key]
        }
    }

    private var tree: [String: [DirectoryChild]] {
        [
            "/": [dir("Users"), dir("Applications"), dir("System"), file("notes.txt")],
            "/Users": [dir("me"), dir("Shared")],
            "/Users/me": [
                dir("Documents"), dir("Downloads"), dir("Docs"), dir("documents-old"), dir("Desktop"),
                dir(".config"), dir(".cache"), file("readme.md"),
                DirectoryChild(name: "Tool.app", isDirectory: true, isPackage: true),
            ],
        ]
    }

    private func names(_ completion: PathCompletion) -> [String] { completion.candidates.map(\.name) }

    // MARK: - 기본 동작

    @Test func completesLastComponentWithDirectoriesOnly() {
        let result = completer(tree).completions(for: "/Users/me/D")

        #expect(names(result) == ["Desktop", "Docs", "Documents", "Downloads", "documents-old"])
        #expect(result.candidates.first?.text == "/Users/me/Desktop/")
        #expect(result.candidates.first?.url.path == "/Users/me/Desktop")
    }

    @Test func excludesFilesAndPackages() {
        let result = completer(tree).completions(for: "/Users/me/")

        #expect(!names(result).contains("readme.md"))
        #expect(!names(result).contains("Tool.app"))
        #expect(completer(tree).completions(for: "/").candidates.map(\.name) == ["Applications", "System", "Users"])
    }

    @Test func isCaseInsensitiveButExactCaseComesFirst() {
        let result = completer(tree).completions(for: "/Users/me/do")

        // 대소문자까지 맞는 것(documents-old)이 먼저, 나머지는 이름순.
        #expect(names(result) == ["documents-old", "Docs", "Documents", "Downloads"])
    }

    @Test func emptyFragmentListsAllVisibleChildren() {
        let result = completer(tree).completions(for: "/Users/")

        #expect(names(result) == ["me", "Shared"])
        #expect(result.commonPrefix == "/Users/")
    }

    // MARK: - 숨김 폴더

    @Test func hiddenFoldersAreHiddenByDefault() {
        let result = completer(tree).completions(for: "/Users/me/")

        #expect(!names(result).contains(".config"))
    }

    @Test func hiddenFoldersAppearWhenFragmentStartsWithDot() {
        let result = completer(tree).completions(for: "/Users/me/.")

        #expect(names(result) == [".cache", ".config"])
        #expect(completer(tree).completions(for: "/Users/me/.co").candidates.map(\.name) == [".config"])
    }

    // MARK: - ~ 와 슬래시

    @Test func expandsTildeButKeepsItInText() {
        let result = completer(tree).completions(for: "~/Desktop")

        #expect(names(result) == ["Desktop"])
        #expect(result.candidates[0].text == "~/Desktop/")
        #expect(result.candidates[0].url.path == "/Users/me/Desktop")
    }

    @Test func tildeSlashListsHomeChildren() {
        let result = completer(tree).completions(for: "~/Down")

        #expect(result.commonPrefix == "~/Downloads/")
        #expect(completer(tree).completions(for: "~/").candidates.count == 5)
    }

    @Test func lonelyTildeSuggestsHome() {
        let result = completer(tree).completions(for: "~")

        #expect(result.commonPrefix == "~/")
        #expect(result.candidates.map(\.text) == ["~/"])
    }

    @Test func tildeWithUserNameIsNotSupported() {
        #expect(completer(tree).completions(for: "~me/D").candidates.isEmpty)
    }

    @Test func homeWithTrailingSlashIsHandled() {
        let result = completer(tree, home: "/Users/me/").completions(for: "~/Desk")

        #expect(result.candidates.map(\.text) == ["~/Desktop/"])
    }

    @Test func completesFolderNameWithoutTrailingSlash() {
        let result = completer(tree).completions(for: "/Users")

        #expect(names(result) == ["Users"])
        #expect(result.commonPrefix == "/Users/")
    }

    @Test func trailingSlashMeansListChildrenOfThatFolder() {
        let result = completer(tree).completions(for: "/Users/me/")

        #expect(result.candidates.count == 5)
        #expect(result.candidates.allSatisfy { $0.text.hasPrefix("/Users/me/") })
    }

    // MARK: - 없음

    @Test func noMatchReturnsNothingAndKeepsInput() {
        let result = completer(tree).completions(for: "/Users/me/zzz")

        #expect(result.candidates.isEmpty)
        #expect(result.commonPrefix == "/Users/me/zzz")
    }

    @Test func nonexistentParentReturnsNothing() {
        let result = completer(tree).completions(for: "/Nope/Deeper/a")

        #expect(result.candidates.isEmpty)
        #expect(result.commonPrefix == "/Nope/Deeper/a")
    }

    @Test func emptyAndRelativeInputReturnNothing() {
        #expect(completer(tree).completions(for: "").candidates.isEmpty)
        #expect(completer(tree).completions(for: "   ").candidates.isEmpty)
        #expect(completer(tree).completions(for: "Users/m").candidates.isEmpty)
    }

    @Test func leadingWhitespaceIsIgnored() {
        #expect(completer(tree).completions(for: "  /Users/me/Desk").candidates.map(\.name) == ["Desktop"])
    }

    // MARK: - 공통 접두사(Tab)

    @Test func commonPrefixExtendsTypedText() {
        let result = completer(tree).completions(for: "/Users/me/Dow")
        #expect(result.commonPrefix == "/Users/me/Downloads/")

        let several = completer(tree).completions(for: "/Users/me/Doc")
        // Docs, Documents, documents-old 중 Doc 뒤에 더 공통인 글자가 없다.
        #expect(several.commonPrefix == "/Users/me/Doc")

        let wide = completer(tree).completions(for: "/Users/me/D")
        #expect(wide.commonPrefix == "/Users/me/D")
    }

    @Test func commonPrefixGrowsAcrossCandidates() {
        let local = completer(["/": [dir("project-alpha"), dir("project-beta"), dir("Project-gamma")]])

        let result = local.completions(for: "/pr")

        #expect(result.commonPrefix == "/project-")
    }

    @Test func commonPrefixNeverReplacesTypedTextWithSameLength() {
        let local = completer(["/": [dir("Alpha"), dir("alpine")]])

        #expect(local.completions(for: "/Alp").commonPrefix == "/Alp")
        #expect(local.completions(for: "/al").commonPrefix == "/alp")
    }

    @Test func singleCandidateUsesRealNameCase() {
        #expect(completer(tree).completions(for: "/Users/me/desk").commonPrefix == "/Users/me/Desktop/")
    }

    @Test func limitCapsCandidatesButNotCommonPrefix() {
        let result = completer(["/": [dir("item-a"), dir("item-b"), dir("item-c")]]).completions(for: "/i", limit: 2)

        #expect(result.candidates.count == 2)
        #expect(result.commonPrefix == "/item-")
    }

    // MARK: - 한글

    @Test func koreanMatchesAcrossNFCAndNFD() {
        let nfd = "한글문서".decomposedStringWithCanonicalMapping
        let nfc = "한글문서".precomposedStringWithCanonicalMapping
        #expect(Array(nfd.unicodeScalars) != Array(nfc.unicodeScalars))

        // 디스크에는 NFD, 입력은 NFC.
        let fromDisk = completer(["/": [dir(nfd)]]).completions(for: "/" + "한글".precomposedStringWithCanonicalMapping)
        #expect(names(fromDisk) == [nfd])

        // 디스크에는 NFC, 입력은 NFD.
        let fromInput = completer(["/": [dir(nfc)]]).completions(for: "/" + "한글".decomposedStringWithCanonicalMapping)
        #expect(names(fromInput) == [nfc])
    }

    @Test func koreanIncompleteSyllableMatchesByJamo() {
        let local = completer(["/": [dir("한글"), dir("하나"), dir("가나")]])

        // 미완성 "하"는 "한글"과 "하나" 둘 다와 맞지만, 완성된 "한"은 "하나"와 맞지 않는다.
        #expect(names(local.completions(for: "/하")) == ["하나", "한글"])
        #expect(names(local.completions(for: "/한")) == ["한글"])
    }

    @Test func koreanSortsNaturally() {
        let local = completer(["/": [dir("문서10"), dir("문서2"), dir("문서1")]])

        #expect(names(local.completions(for: "/문서")) == ["문서1", "문서2", "문서10"])
    }

    // MARK: - 기본 lister

    @Test func fileSystemListerReadsRealDirectory() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-complete-\(UUID().uuidString)", isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: root.appendingPathComponent("Alpha"), withIntermediateDirectories: true)
        try manager.createDirectory(at: root.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        try manager.createDirectory(at: root.appendingPathComponent("Tool.app"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("alpha.txt"))
        try manager.createSymbolicLink(at: root.appendingPathComponent("Link"), withDestinationURL: root.appendingPathComponent("Alpha"))
        defer { try? manager.removeItem(at: root) }

        let completer = PathCompleter()

        #expect(completer.completions(for: root.path + "/al").candidates.map(\.name) == ["Alpha"])
        #expect(completer.completions(for: root.path + "/").candidates.map(\.name) == ["Alpha", "Link"])
        #expect(completer.completions(for: root.path + "/.").candidates.map(\.name) == [".hidden"])
        #expect(completer.completions(for: root.path + "/missing/x").candidates.isEmpty)
    }
}
