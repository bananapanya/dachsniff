import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class PathResolverTests {
    private let resolver = PathResolver()
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("file.txt"))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func resolvesExistingDirectory() throws {
        let resolved = try resolver.resolveDirectory("  \(root.path)  ")

        #expect(resolved.lastPathComponent == root.lastPathComponent)
    }

    @Test func expandsTilde() throws {
        let resolved = try resolver.resolveDirectory("~")

        #expect(resolved.path == NSHomeDirectory())
    }

    @Test func rejectsEmptyInput() {
        #expect(throws: PathResolutionError.empty) {
            try resolver.resolveDirectory("   ")
        }
    }

    @Test func rejectsRelativePath() {
        #expect(throws: PathResolutionError.notAbsolute("some/dir")) {
            try resolver.resolveDirectory("some/dir")
        }
    }

    @Test func rejectsMissingPath() {
        let missing = root.appendingPathComponent("missing").path

        #expect(throws: PathResolutionError.notFound(missing)) {
            try resolver.resolveDirectory(missing)
        }
    }

    @Test func rejectsFilePath() {
        let filePath = root.appendingPathComponent("file.txt").path

        #expect(throws: PathResolutionError.notDirectory(filePath)) {
            try resolver.resolveDirectory(filePath)
        }
    }
}
