import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct OpenRequestParserTests {
    /// 폴더 `/a`, `/a/dir`, `/Volumes/X`, 파일 `/a/f1`, `/a/f2`, `/b/f3`만 있는 가짜 파일 시스템.
    private let parser = OpenRequestParser { url in
        switch url.path {
        case "/", "/a", "/a/dir", "/Volumes/X": return true
        case "/a/f1", "/a/f2", "/b/f3": return false
        default: return nil
        }
    }

    private func file(_ path: String) -> URL { URL(fileURLWithPath: path) }

    @Test func foldersOpenDirectly() {
        let requests = parser.requests(opening: [file("/a"), file("/Volumes/X")])
        #expect(requests == [.openFolder(file("/a")), .openFolder(file("/Volumes/X"))])
    }

    @Test func filesAreRevealedInTheirFolderGroupedByParent() {
        let requests = parser.requests(opening: [file("/a/f1"), file("/b/f3"), file("/a/f2")])
        #expect(requests == [
            .reveal(folder: file("/a"), selecting: [file("/a/f1"), file("/a/f2")]),
            .reveal(folder: file("/b"), selecting: [file("/b/f3")]),
        ])
    }

    @Test func foldersComeBeforeFileReveals() {
        let requests = parser.requests(opening: [file("/a/f1"), file("/a/dir")])
        #expect(requests == [
            .openFolder(file("/a/dir")),
            .reveal(folder: file("/a"), selecting: [file("/a/f1")]),
        ])
    }

    @Test func ignoresNonFileURLsMissingPathsAndDuplicates() {
        let requests = parser.requests(opening: [
            URL(string: "https://example.com/a")!, file("/missing"), file("/a"), file("/a/../a"),
        ])
        #expect(requests == [.openFolder(file("/a"))])
    }

    @Test func revealSelectsFolderInsideItsParent() {
        let requests = parser.requests(revealing: [file("/a/dir"), file("/a/f1")])
        #expect(requests == [.reveal(folder: file("/a"), selecting: [file("/a/dir"), file("/a/f1")])])
    }

    @Test func revealOfRootOpensRoot() {
        #expect(parser.requests(revealing: [file("/")]) == [.openFolder(file("/"))])
    }

    @Test func revealSkipsMissingItems() {
        #expect(parser.requests(revealing: [file("/nope")]).isEmpty)
    }

    @Test func fileReferenceURLsResolveToPaths() throws {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-open-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let real = OpenRequestParser()
        let reference = try #require((temp as NSURL).fileReferenceURL())

        let requests = real.requests(opening: [reference])

        #expect(requests.count == 1)
        guard case .openFolder(let url) = requests[0] else { Issue.record("폴더 요청이 아님"); return }
        #expect(url.resolvingSymlinksInPath().path == temp.resolvingSymlinksInPath().path)
    }
}
