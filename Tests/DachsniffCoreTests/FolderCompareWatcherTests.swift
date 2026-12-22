import Foundation
import Testing
@testable import DachsniffCore

@Suite struct FolderCompareWatcherTests {
    private func path(_ path: String, _ flags: FileEventFlags, root: String = "/백업") -> String? {
        FolderCompareWatcher.changedPath(FileEvent(path: path, flags: flags, id: 1), in: root)
    }

    @Test func reportsOnlyWhatChangesTheComparison() {
        #expect(path("/백업/사진/a.jpg", [.created, .isFile]) == "사진/a.jpg")
        #expect(path("/백업/a", [.modified, .xattrModified]) == "a")
        #expect(path("/백업/a", [.xattrModified, .inodeMetaModified, .finderInfoModified]) == nil)
        for name in [".DS_Store", "사진/@eaDir/a.jpg", ".Spotlight-V100/Store", "._a"] {
            #expect(path("/백업/\(name)", .modified) == nil)
        }
        #expect(path("/백업 2/a", .created) == nil)
        // 무엇이 바뀌었는지 모르거나 폴더째 사라졌다.
        #expect(path("/백업", [.mustScanSubDirs, .kernelDropped]) == "")
        #expect(path("/백업", [.renamed, .isDirectory]) == "")
        #expect(path("/백업", [.xattrModified, .isDirectory]) == nil)
        #expect(path("/a", .created, root: "/") == "a")
    }

    @Test func hearsAnotherProcessButNotThisOne() async throws {
        let sandbox = try FolderCompareSandbox()
        let link = sandbox.root.appendingPathComponent("링크")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.right)
        let queue = DispatchQueue(label: "test")
        var changes: [String] = []
        let watcher = try #require(FolderCompareWatcher(left: sandbox.left, right: link, queue: queue) { side, paths in
            changes += paths.map { "\(side) \($0)" }
        })
        try sandbox.file(.left, "이 앱이 만든 파일")
        try run("printf 1 > \"$1\"", sandbox.url(.right, "다른 앱의 파일"))
        for _ in 0..<500 where queue.sync(execute: { changes.isEmpty }) { try await Task.sleep(nanoseconds: 10_000_000) }
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(queue.sync { Set(changes) } == ["right 다른 앱의 파일"])
        withExtendedLifetime(watcher) {}
        #expect(FolderCompareWatcher(left: sandbox.left, right: sandbox.root.appendingPathComponent("없음"), queue: queue) { _, _ in } == nil)
    }

    /// 다른 프로세스에서 한다.
    private func run(_ script: String, _ files: URL...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh"] + files.map(\.path)
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }
}
