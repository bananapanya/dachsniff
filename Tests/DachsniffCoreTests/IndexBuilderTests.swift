import Testing
import Foundation
@testable import DachsniffCore

@Suite final class IndexBuilderTests {
    private let tree: TemporaryTree

    init() throws {
        tree = try TemporaryTree("builder")
        try tree.makeFile("docs/report.pdf", bytes: 1234)
        try tree.makeFile("docs/sub/notes.txt", bytes: 5)
        try tree.makeFile(".hidden-file")
        try tree.makeFile(".secret/inside.txt")
        try tree.makeFile("skip-me/junk.bin")
        try tree.makeFile("node_cache/junk.bin")
        try tree.makeFile("한글폴더/문서.txt".decomposedStringWithCanonicalMapping)
        try FileManager.default.createSymbolicLink(atPath: tree.fullPath("link-to-docs"), withDestinationPath: tree.fullPath("docs"))
    }

    private func build(_ exclusions: IndexExclusions = .none) -> (FileIndex, IndexBuilder.Report) {
        let index = FileIndex()
        let builder = IndexBuilder(index: index, exclusions: exclusions, threadCount: 4)
        let report = builder.build(roots: [tree.path])
        return (index, report)
    }

    @Test func finalReportCannotOvertakeLastWorkerProgress() throws {
        let tiny = try TemporaryTree("last-progress")
        try tiny.makeFile("only.txt")
        let builder = IndexBuilder(index: FileIndex(), exclusions: .none, threadCount: 1)
        builder.progressInterval = 0
        let caller = Thread.current
        let workerDone = DispatchSemaphore(value: 0)
        let report = builder.build(roots: [tiny.path]) { _ in
            if Thread.current === caller {
                #expect(workerDone.wait(timeout: .now()) == .success)
            } else {
                // 작업자의 마지막 알림이 늦어져도 최종 보고가 먼저 나가면 안 된다.
                Thread.sleep(forTimeInterval: 0.05)
                workerDone.signal()
            }
        }
        #expect(report.progress.entries == 1)
    }

    @Test func indexesNamesTypesSizesAndDates() throws {
        let (index, report) = build()

        let id = try #require(index.lookup(path: tree.fullPath("docs/report.pdf")))
        let entry = try #require(index.entry(id))
        #expect(entry.size == 1234)
        #expect(!entry.isDirectory)
        #expect(abs(entry.modificationDate.timeIntervalSinceNow) < 120)
        #expect(index.entry(try #require(index.lookup(path: tree.fullPath("docs/sub"))))?.isDirectory == true)
        #expect(report.progress.entries == index.count)
        #expect(report.progress.directories >= 6)
        #expect(!report.cancelled)
    }

    @Test func includesHiddenFilesAndMarksThem() throws {
        let (index, _) = build()

        let inside = try #require(index.lookup(path: tree.fullPath(".secret/inside.txt")))
        #expect(index.entry(inside)?.isHidden == true)
        #expect(index.lookup(path: tree.fullPath(".hidden-file")) != nil)
        #expect(try index.paths("inside") { $0.includeHidden = false }.isEmpty)
    }

    @Test func doesNotFollowSymlinks() throws {
        let (index, _) = build()

        let link = try #require(index.lookup(path: tree.fullPath("link-to-docs")))
        #expect(index.entry(link)?.isSymlink == true)
        #expect(index.entry(link)?.isDirectory == false)
        #expect(index.children(of: link).isEmpty)
        #expect(try index.paths("report.pdf") == [tree.fullPath("docs/report.pdf")])
    }

    @Test func appliesPathAndNameExclusions() throws {
        let exclusions = IndexExclusions(paths: [tree.fullPath("skip-me")], directoryNames: ["node_cache"])
        let (index, _) = build(exclusions)

        #expect(index.lookup(path: tree.fullPath("skip-me")) == nil)
        #expect(index.lookup(path: tree.fullPath("node_cache")) == nil)
        #expect(try index.paths("junk").isEmpty)
        #expect(index.lookup(path: tree.fullPath("docs")) != nil)
    }

    @Test func defaultExclusionsDoNotHideATreeInsideAnExcludedPath() throws {
        // 임시 폴더는 /private/var/folders 아래지만 루트로 주면 색인한다.
        let (index, _) = build(.default)

        #expect(index.lookup(path: tree.fullPath("docs/report.pdf")) != nil)
    }

    @Test func findsDecomposedKoreanNames() throws {
        let (index, _) = build()

        #expect(try index.paths("문서").count == 1)
        #expect(try index.paths("한글폴더").count == 1)
    }

    @Test func countsUnreadableDirectoriesAndKeepsGoing() throws {
        try tree.makeFile("locked/secret.txt")
        chmod(tree.fullPath("locked"), 0)

        let (index, report) = build()

        #expect(report.progress.permissionDenied == 1)
        #expect(report.deniedPaths == [tree.fullPath("locked")])
        #expect(index.lookup(path: tree.fullPath("locked")) != nil)
        #expect(index.lookup(path: tree.fullPath("locked/secret.txt")) == nil)
        #expect(index.lookup(path: tree.fullPath("docs/sub/notes.txt")) != nil)
    }

    @Test func rebuildingARootReplacesItsContents() throws {
        let index = FileIndex()
        IndexBuilder(index: index, exclusions: .none).build(roots: [tree.path])
        let first = index.count
        try tree.remove("docs")

        IndexBuilder(index: index, exclusions: .none).build(roots: [tree.path])

        #expect(index.count == first - 4)
        #expect(index.rootPaths == [tree.path])
    }

    @Test func cancelStopsEarly() throws {
        let index = FileIndex()
        let builder = IndexBuilder(index: index, exclusions: .none)
        builder.cancel()

        let report = builder.build(roots: [tree.path])

        #expect(report.cancelled)
        #expect(index.count == 0)
    }

    @Test func reportsProgress() throws {
        let index = FileIndex()
        let builder = IndexBuilder(index: index, exclusions: .none)
        builder.progressInterval = 0
        let updates = LockedCounter()

        builder.build(roots: [tree.path]) { _ in updates.increment() }

        #expect(updates.value > 0)
    }
}

final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}
