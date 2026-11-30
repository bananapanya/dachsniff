import XCTest
@testable import FinderPlusCore

final class FileItemSorterTests: XCTestCase {
    private func file(_ name: String, size: Int64 = 0) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, isDirectory: false, size: size)
    }

    private func folder(_ name: String) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/tmp/\(name)", isDirectory: true), name: name, isDirectory: true)
    }

    func testFoldersComeFirstRegardlessOfDirection() {
        let items = [file("a.txt"), folder("z")]

        XCTAssertEqual(FileItemSorter.sorted(items, by: .name, ascending: true).map(\.name), ["z", "a.txt"])
        XCTAssertEqual(FileItemSorter.sorted(items, by: .name, ascending: false).map(\.name), ["z", "a.txt"])
    }

    func testNameUsesNaturalNumberOrder() {
        let items = [file("file10"), file("file2"), file("file1")]

        let names = FileItemSorter.sorted(items, by: .name, ascending: true).map(\.name)

        XCTAssertEqual(names, ["file1", "file2", "file10"])
    }

    func testSizeDescending() {
        let items = [file("small", size: 1), file("big", size: 100), file("mid", size: 10)]

        let names = FileItemSorter.sorted(items, by: .size, ascending: false).map(\.name)

        XCTAssertEqual(names, ["big", "mid", "small"])
    }

    func testPackageIsTreatedAsFile() {
        let app = FileItem(url: URL(fileURLWithPath: "/tmp/A.app"), name: "A.app", isDirectory: true, isPackage: true)

        let names = FileItemSorter.sorted([app, folder("z")], by: .name, ascending: true).map(\.name)

        XCTAssertEqual(names, ["z", "A.app"])
    }
}
