import Testing
import Foundation
@testable import DachsniffCore

@Suite final class PathResolverTests {
    private let resolver = PathResolver()
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dachsniff-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("file.txt"))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func resolvesExistingDirectory() throws {
        let resolved = try resolver.resolve("  \(root.path)  ")

        #expect(resolved.folder.lastPathComponent == root.lastPathComponent)
        #expect(resolved.file == nil)
    }

    @Test func expandsTilde() throws {
        let resolved = try resolver.resolve("~")

        #expect(resolved.folder.path == NSHomeDirectory())
    }

    @Test func rejectsEmptyInput() {
        #expect(throws: PathResolutionError.empty) {
            try resolver.resolve("   ")
        }
    }

    @Test func rejectsRelativePath() {
        #expect(throws: PathResolutionError.notAbsolute("some/dir")) {
            try resolver.resolve("some/dir")
        }
    }

    @Test func rejectsMissingPath() {
        let missing = root.appendingPathComponent("missing").path

        #expect(throws: PathResolutionError.notFound(missing)) {
            try resolver.resolve(missing)
        }
    }

    @Test func opensTheFolderOfAFile() throws {
        let resolved = try resolver.resolve(root.appendingPathComponent("file.txt").path)

        #expect(resolved.folder.lastPathComponent == root.lastPathComponent)
        #expect(resolved.file?.lastPathComponent == "file.txt")
    }

    /// 목록은 디스크에 적힌 이름으로 파일을 찾아 고른다.
    @Test func findsAFileTypedInAnotherCase() throws {
        guard try root.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames != true else { return }

        let resolved = try resolver.resolve(root.path + "/FILE.TXT")

        #expect(resolved.file?.lastPathComponent == "file.txt")
    }

    /// 터미널이나 문서에서 붙여 넣은 모양.
    @Test func acceptsPastedForms() throws {
        let folder = root.appendingPathComponent("새 폴더 (1)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.path
        let forms = [
            "'\(path)'", "\"\(path)\"",
            path.replacingOccurrences(of: " ", with: "\\ ").replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)"),
            folder.absoluteString, "file://" + path,
        ]
        for form in forms {
            #expect(try resolver.resolve(form).folder.lastPathComponent == "새 폴더 (1)", "\(form)")
        }
    }

    @Test func literalNameComesFirst() throws {
        for name in ["a\\ b", "'c'"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("a b"), withIntermediateDirectories: true)

        #expect(try resolver.resolve(root.path + "/a\\ b").folder.lastPathComponent == "a\\ b")
        #expect(try resolver.resolve(root.path + "/'c'").folder.lastPathComponent == "'c'")
    }

    @Test func reportsWhatWasTyped() {
        #expect(throws: PathResolutionError.notFound("'/없는/폴더'")) { try resolver.resolve(" '/없는/폴더' ") }
        #expect(throws: PathResolutionError.notAbsolute("'상대/폴더'")) { try resolver.resolve("'상대/폴더'") }
    }
}
