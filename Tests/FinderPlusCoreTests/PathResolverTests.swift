import XCTest
@testable import FinderPlusCore

final class PathResolverTests: XCTestCase {
    private let resolver = PathResolver()
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("file.txt"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testResolvesExistingDirectory() throws {
        let resolved = try resolver.resolveDirectory("  \(root.path)  ")

        XCTAssertEqual(resolved.lastPathComponent, root.lastPathComponent)
    }

    func testExpandsTilde() throws {
        let resolved = try resolver.resolveDirectory("~")

        XCTAssertEqual(resolved.path, NSHomeDirectory())
    }

    func testRejectsEmptyInput() {
        XCTAssertThrowsError(try resolver.resolveDirectory("   ")) { error in
            XCTAssertEqual(error as? PathResolutionError, .empty)
        }
    }

    func testRejectsRelativePath() {
        XCTAssertThrowsError(try resolver.resolveDirectory("some/dir")) { error in
            XCTAssertEqual(error as? PathResolutionError, .notAbsolute("some/dir"))
        }
    }

    func testRejectsMissingPath() {
        let missing = root.appendingPathComponent("missing").path

        XCTAssertThrowsError(try resolver.resolveDirectory(missing)) { error in
            XCTAssertEqual(error as? PathResolutionError, .notFound(missing))
        }
    }

    func testRejectsFilePath() {
        let filePath = root.appendingPathComponent("file.txt").path

        XCTAssertThrowsError(try resolver.resolveDirectory(filePath)) { error in
            XCTAssertEqual(error as? PathResolutionError, .notDirectory(filePath))
        }
    }
}
