import Testing
import Foundation
@testable import DachsniffCore

@Suite final class OpenWithRepresentativesTests {
    private let tree: TemporaryTree

    init() throws {
        tree = try TemporaryTree("open-with")
    }

    private func file(_ name: String) throws -> URL {
        try tree.makeFile(name)
        return tree.url(name)
    }

    private func systemType(of url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        return "\(values?.contentType?.identifier ?? "?")|\(values?.isDirectory ?? false)"
    }

    @Test func asksOncePerExtension() throws {
        var urls: [URL] = []
        for number in 0..<30 { urls.append(try file("\(number).\(["txt", "TXT", "png"][number % 3])")) }
        var asked = 0
        let selected = OpenWithRepresentatives.select(from: urls) { asked += 1; return self.systemType(of: $0) }
        #expect(selected == [urls[0], urls[2]])
        #expect(asked == 2)
    }

    /// 확장자가 달라도 종류가 같으면 하나만 남긴다.
    @Test func keepsOneFilePerType() throws {
        let urls = [try file("a.jpg"), try file("b.jpeg"), try file("c.png")]
        #expect(OpenWithRepresentatives.select(from: urls, type: systemType) == [urls[0], urls[2]])
    }

    /// 확장자는 같아도 종류가 다른 것: 가상본, 심볼릭 링크, 폴더.
    @Test func lookAlikesAreToldApart() throws {
        let text = try file("a.txt"), other = try file("z.txt")
        let alias = tree.url("alias.txt"), link = tree.url("link.txt"), folder = tree.url("folder.txt")
        try URL.writeBookmarkData(text.bookmarkData(options: .suitableForBookmarkFile), to: alias)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: text)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let urls = [alias, text, link, folder, other]
        #expect(OpenWithRepresentatives.select(from: urls, type: systemType) == [alias, text, link, folder])
    }

    /// 확장자가 없으면 형식 코드 같은 것으로 종류가 갈리므로 하나씩 묻는다. 사라진 파일도 그렇다.
    @Test func filesThatCannotBeGroupedAreAskedOneByOne() throws {
        let urls = [try file("one"), try file("two"), tree.url("gone.txt")]
        var asked: [URL] = []
        _ = OpenWithRepresentatives.select(from: urls) { asked.append($0); return "" }
        #expect(asked == urls)
    }
}
