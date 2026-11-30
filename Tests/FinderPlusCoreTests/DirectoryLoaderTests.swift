import XCTest
@testable import FinderPlusCore

final class DirectoryLoaderTests: XCTestCase {
    private let loader = DirectoryLoader()
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("folder", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Data("abc".utf8).write(to: root.appendingPathComponent("file.txt"))
        try Data().write(to: root.appendingPathComponent(".hidden"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testSkipsHiddenFilesByDefault() throws {
        let names = try loader.load(root, includeHidden: false).map(\.name).sorted()

        XCTAssertEqual(names, ["file.txt", "folder"])
    }

    func testIncludesHiddenFilesWhenRequested() throws {
        let names = try loader.load(root, includeHidden: true).map(\.name).sorted()

        XCTAssertEqual(names, [".hidden", "file.txt", "folder"])
    }

    func testReadsFileAndFolderAttributes() throws {
        let items = try loader.load(root, includeHidden: false)
        let file = try XCTUnwrap(items.first(where: { $0.name == "file.txt" }))
        let folder = try XCTUnwrap(items.first(where: { $0.name == "folder" }))

        XCTAssertEqual(file.size, 3)
        XCTAssertFalse(file.isBrowsable)
        XCTAssertNil(folder.size)
        XCTAssertTrue(folder.isBrowsable)
    }

    func testThrowsForMissingDirectory() {
        let missing = root.appendingPathComponent("missing", isDirectory: true)

        XCTAssertThrowsError(try loader.load(missing, includeHidden: false))
    }
}
