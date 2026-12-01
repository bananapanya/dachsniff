import Testing
import Foundation
@testable import DachsniffCore

/// 실제 파일 시스템의 성긴 파일로 할당 크기(디스크에서 차지하는 크기)를 확인한다.
@Suite final class AllocatedSizeTests {
    private let tree: TemporaryTree
    private static let logical: Int64 = 1 << 30

    init() throws {
        tree = try TemporaryTree("allocated")
        try makeSparseFile("vm/disk.img")
        try tree.makeFile("vm/notes.txt", bytes: 10_000)
    }

    /// 1 GB로 늘리고 앞에 몇 바이트만 쓴다. 나머지는 구멍이라 디스크를 차지하지 않는다.
    private func makeSparseFile(_ relative: String) throws {
        try FileManager.default.createDirectory(
            at: tree.url(relative).deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let fd = open(tree.fullPath(relative), O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        try #require(fd >= 0)
        defer { close(fd) }
        try #require(ftruncate(fd, off_t(Self.logical)) == 0)
        let written = Array("sparse".utf8).withUnsafeBytes { pwrite(fd, $0.baseAddress, $0.count, 0) }
        try #require(written == 6)
    }

    @Test func scannerReportsAllocatedSizeBesideLogicalSize() throws {
        guard case .success(let listing) = DirectoryScanner.list(tree.fullPath("vm")) else {
            Issue.record("폴더를 읽지 못했다")
            return
        }
        let names = listing.items.indices.map { listing.name(at: $0) }
        let image = try #require(names.firstIndex(of: "disk.img").map { listing.items[$0] })
        #expect(image.size == Self.logical)
        #expect(image.allocated > 0)
        #expect(image.allocated < 16 * 1024 * 1024)

        let notes = try #require(names.firstIndex(of: "notes.txt").map { listing.items[$0] })
        #expect(notes.size == 10_000)
        #expect(notes.allocated >= 10_000)
    }

    @Test func lstatAttributesReportAllocatedSize() throws {
        let attributes = try #require(DirectoryScanner.attributes(of: tree.fullPath("vm/disk.img")))
        #expect(attributes.size == Self.logical)
        #expect(attributes.allocated > 0 && attributes.allocated < 16 * 1024 * 1024)

        let folder = try #require(DirectoryScanner.attributes(of: tree.fullPath("vm")))
        #expect(folder.size == 0 && folder.allocated == 0)
    }

    @Test func folderTotalsUseAllocatedSizeAfterIndexing() throws {
        let index = FileIndex()
        IndexBuilder(index: index, exclusions: .none).build(roots: [tree.path])

        let image = try #require(index.lookup(path: tree.fullPath("vm/disk.img")))
        #expect(index.entry(image)?.size == Self.logical)
        let total = try #require(index.folderSizes().size(ofFolderAt: tree.fullPath("vm")))
        #expect(total >= 10_000)
        #expect(total < 16 * 1024 * 1024)
    }

    /// 구멍을 채우면 논리 크기와 수정일이 그대로여도 할당 크기가 바뀐다. 폴더 다시 읽기가 이를 반영해야 한다.
    @Test func rescanPicksUpAChangeInAllocatedSizeAlone() throws {
        let index = FileIndex()
        IndexBuilder(index: index, exclusions: .none).build(roots: [tree.path])
        let updater = IndexUpdater(index: index, exclusions: .none, lastEventID: 1)
        let path = tree.fullPath("vm/disk.img")
        let image = try #require(index.lookup(path: path))
        let before = try #require(index.entry(image))

        let fd = open(path, O_WRONLY)
        try #require(fd >= 0)
        let chunk = [UInt8](repeating: 0x5A, count: 4 * 1024 * 1024)
        let written = chunk.withUnsafeBytes { pwrite(fd, $0.baseAddress, $0.count, off_t(Self.logical / 2)) }
        close(fd)
        try #require(written == chunk.count)
        try FileManager.default.setAttributes([.modificationDate: before.modificationDate], ofItemAtPath: path)

        let outcome = updater.apply([FileEvent(path: tree.fullPath("vm"), flags: .mustScanSubDirs, id: 2, inode: nil)])

        let after = try #require(index.entry(image))
        #expect(after.size == before.size)
        #expect(after.modificationDate == before.modificationDate)
        #expect(after.allocatedSize >= before.allocatedSize + Int64(chunk.count))
        #expect(outcome.appliedPaths >= 1)
    }
}
