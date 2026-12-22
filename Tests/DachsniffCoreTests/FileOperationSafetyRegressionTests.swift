import Foundation
import Testing
@testable import DachsniffCore

@Suite struct FileOperationSafetyRegressionTests {
    /// 압축 없는 zip을 바이트 그대로 만든다(이름 인코딩과 권한을 시험이 정하기 위해).
    private func storedZip(_ entries: [(name: [UInt8], mode: UInt32, data: String)]) -> Data {
        func le(_ value: UInt32, _ count: Int) -> [UInt8] {
            (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * UInt32($0))) }
        }
        func crc(_ bytes: [UInt8]) -> UInt32 {
            ~bytes.reduce(~UInt32(0)) { sum, byte in
                (0..<8).reduce(sum ^ UInt32(byte)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
            }
        }
        var body: [UInt8] = [], directory: [UInt8] = []
        for entry in entries {
            let data = Array(entry.data.utf8), offset = UInt32(body.count)
            let common = le(20, 2) + le(0, 2) + le(0, 2) + le(0, 2) + le(0x5C21, 2) + le(crc(data), 4)
                + le(UInt32(data.count), 4) + le(UInt32(data.count), 4) + le(UInt32(entry.name.count), 2) + le(0, 2)
            body += le(0x0403_4B50, 4) + common + entry.name + data
            directory += le(0x0201_4B50, 4) + le(0x0314, 2) + common + le(0, 2) + le(0, 2) + le(0, 2)
                + le(entry.mode << 16, 4) + le(offset, 4) + entry.name
        }
        let end = le(0x0605_4B50, 4) + le(0, 4) + le(UInt32(entries.count), 2) + le(UInt32(entries.count), 2)
            + le(UInt32(directory.count), 4) + le(UInt32(body.count), 4) + le(0, 2)
        return Data(body + directory + end)
    }

    /// 둘째 파일을 복사하는 동안 이미 복사한 첫 파일을 고치고 새 파일을 만든다. 둘 다 어딘가에 남아야 한다.
    @Test func crossVolumeFolderMoveKeepsEditsMadeDuringCopy() async throws {
        let box = try FileOperationSandbox()
        for name in ["a.bin", "b.bin"] {
            try box.file("proj/sub/\(name)")
            try Data(repeating: 0x41, count: 4 << 20).write(to: box.url("proj/sub/\(name)"))
        }
        let out = try box.folder("out")
        var options = FileOperationOptions.crossVolume
        options.tuning.allowsCloning = false
        var first: String?
        var edited = false
        options.tuning.onDataChunk = {
            guard !edited, let temporary = box.names(in: "out").first else { return }
            let names = box.names(in: "out/\(temporary)/sub")
            if first == nil { first = names.first }
            guard names.count == 2, let first else { return }
            edited = true
            try? Data("나중에 저장한 내용".utf8).write(to: box.url("proj/sub/\(first)"))
            try? Data("새 파일".utf8).write(to: box.url("proj/sub/new.txt"))
        }
        _ = await box.run(.move([box.url("proj")], to: out), options: options)
        let name = try #require(first)
        try #require(edited)
        #expect([box.read("proj/sub/\(name)"), box.read("out/proj/sub/\(name)")].contains("나중에 저장한 내용"))
        #expect([box.read("proj/sub/new.txt"), box.read("out/proj/sub/new.txt")].contains("새 파일"))
    }

    @Test func retryingUndeletableCrossVolumeMoveNeverLeavesFilesOnlyInTrash() async throws {
        let box = try FileOperationSandbox()
        for index in 0..<8 { try box.file("src/d/f\(index).txt") }
        try box.file("src/d/locked.txt")
        try box.lock("src/d/locked.txt")
        let out = try box.folder("out")
        let first = await box.run(.move([box.url("src/d")], to: out), options: .crossVolume)
        #expect(box.names(in: "src/d").count == 9)
        #expect(first.record.isUndoable)
        let retry = try #require(first.retry)
        var options = FileOperationOptions.crossVolume
        options.retry = retry
        options.defaultConflictAction = .replace
        _ = await box.run(retry.operation, options: options)
        #expect(box.names(in: "src/d").count == 9 || box.names(in: "out/d").count == 9)
    }

    @Test func mergeAllNeverMixesTwoPackages() async throws {
        let box = try FileOperationSandbox()
        try box.file("src/f/doc.rtfd/TXT.rtf", "새 글")
        try box.file("src/f/doc.rtfd/new.png", "새 그림")
        try box.file("dst/f/doc.rtfd/TXT.rtf", "옛 글")
        try box.file("dst/f/doc.rtfd/old.png", "옛 그림")
        let resolver = ScriptedResolver([
            ConflictResolution(.merge, applyToAll: true), ConflictResolution(.keepBoth, applyToAll: true)
        ])
        let result = await box.run(.copy([box.url("src/f")], to: box.url("dst")),
                                   options: FileOperationOptions(conflictResolver: resolver.resolver))
        #expect(result.failures.isEmpty)
        #expect(box.names(in: "dst/f") == ["doc 2.rtfd", "doc.rtfd"])
        #expect(box.names(in: "dst/f/doc.rtfd") == ["TXT.rtf", "old.png"])
    }

    @Test func compressThenExtractKeepsFinderTags() async throws {
        let box = try FileOperationSandbox()
        let file = try box.file("in/a.txt")
        try TagService().setTags([FinderTag(name: "중요", color: .none)], of: file)
        let zip = try #require(await box.run(.compress([file])).resultURLs.first)
        let dest = try box.folder("dest")
        #expect(await box.run(.extract(zip, into: dest, newFolder: false)).failures.isEmpty)
        #expect(box.names(in: "dest") == ["a.txt"])
        #expect(TagService().tags(of: box.url("dest/a.txt")).map(\.name) == ["중요"])
    }

    @Test func extractionNeverDropsCaseCollidingEntriesSilently() async throws {
        let box = try FileOperationSandbox()
        let zip = box.url("d.zip")
        try storedZip([(Array("a.txt".utf8), 0o100644, "하나"), (Array("A.txt".utf8), 0o100644, "둘")]).write(to: zip)
        let result = await box.run(.extract(zip, into: box.root, newFolder: true))
        #expect(!result.failures.isEmpty || box.names(in: "d").count == 2)
        if !result.failures.isEmpty { #expect(box.names() == ["d.zip"]) }
    }

    @Test func extractsKoreanWindowsZip() async throws {
        let box = try FileOperationSandbox()
        let zip = box.url("d.zip")
        // CP949로 적은 "한글.txt"
        try storedZip([([0xC7, 0xD1, 0xB1, 0xDB] + Array(".txt".utf8), 0o100644, "내용")]).write(to: zip)
        let dest = try box.folder("dest")
        let result = await box.run(.extract(zip, into: dest, newFolder: false))
        #expect(result.failures.isEmpty)
        #expect(box.read("dest/한글.txt") == "내용")
    }

    @Test func extractsReadOnlyEntriesFromDownloadedZip() async throws {
        let box = try FileOperationSandbox()
        let dest = try box.folder("dest")
        let file = box.url("file.zip"), folder = box.url("folder.zip")
        try storedZip([(Array("ro.txt".utf8), 0o100444, "내용")]).write(to: file)
        try ExtendedAttributes.write(Data("0081;00000001;Safari;X".utf8), name: "com.apple.quarantine", at: file)
        #expect(await box.run(.extract(file, into: dest, newFolder: false)).failures.isEmpty)
        #expect(box.read("dest/ro.txt") == "내용")
        try storedZip([(Array("ro/".utf8), 0o040555, ""), (Array("ro/x.txt".utf8), 0o100644, "내용")]).write(to: folder)
        #expect(await box.run(.extract(folder, into: dest, newFolder: false)).failures.isEmpty)
        #expect(box.read("dest/ro/x.txt") == "내용")
    }

    @Test func caseOnlyRenameLeavesNoGhostInIndex() throws {
        let tree = try TemporaryTree("case-rename")
        try tree.makeFile("photos/one.txt", bytes: 1)
        let index = FileIndex()
        IndexBuilder(index: index, exclusions: IndexExclusions()).build(roots: [tree.path])
        let updater = IndexUpdater(index: index, exclusions: IndexExclusions(), lastEventID: 99)
        try #require(rename(tree.fullPath("photos"), tree.fullPath("Photos")) == 0)
        var info = stat()
        lstat(tree.fullPath("Photos"), &info)
        updater.apply(["photos", "Photos"].enumerated().map { offset, name in
            FileEvent(path: tree.fullPath(name), flags: [.renamed, .isDirectory], id: 100 + UInt64(offset), inode: UInt64(info.st_ino))
        })
        #expect(index.lookup(path: tree.fullPath("Photos/one.txt")) != nil)
        #expect(index.lookup(path: tree.fullPath("photos/one.txt")) == nil)
    }

    @Test func renamesToKoreanNameTheDiskAccepts() async throws {
        let box = try FileOperationSandbox()
        let file = try box.file("a")
        let name = String(repeating: "가", count: 127)
        #expect(await box.run(.rename(file, to: name)).failures.isEmpty)
        #expect(box.names() == [name])
    }

    @Test func batchRenameCanShiftAndSwapNames() async throws {
        let box = try FileOperationSandbox()
        let one = try box.file("s/x", "1"), two = try box.file("s/xx", "2")
        let shift = await box.run(.batchRename([.init(url: one, name: "xx"), .init(url: two, name: "xxx")]))
        #expect(shift.failures.isEmpty)
        #expect(box.read("s/xx") == "1" && box.read("s/xxx") == "2")
        _ = await box.undo()
        #expect(box.read("s/x") == "1" && box.read("s/xx") == "2")
        let a = try box.file("a", "A"), b = try box.file("b", "B")
        let swap = await box.run(.batchRename([.init(url: a, name: "b"), .init(url: b, name: "a")]))
        #expect(swap.failures.isEmpty)
        #expect(box.read("a") == "B" && box.read("b") == "A")
    }

    /// 셋이 도는 이름과 하나만 바꾸는 항목이 섞여도 한 번에 되돌리고 다시 실행할 수 있다.
    @Test func batchRenameCycleIsOneUndoAndRedo() async throws {
        let box = try FileOperationSandbox()
        let urls = try ["a", "b", "c", "d"].map { try box.file($0, $0) }
        let names = ["b", "c", "a", "e"]
        let result = await box.run(.batchRename(zip(urls, names).map { .init(url: $0, name: $1) }))
        #expect(result.failures.isEmpty)
        #expect(box.names() == ["a", "b", "c", "e"])
        #expect(["a", "b", "c", "e"].map { box.read($0) } == ["c", "a", "b", "d"])
        #expect(Set(result.resultURLs.map(\.lastPathComponent)) == ["a", "b", "c", "e"])
        #expect(try #require(await box.undo()).failures.isEmpty)
        #expect(box.names() == ["a", "b", "c", "d"])
        #expect(["a", "b", "c", "d"].map { box.read($0) } == ["a", "b", "c", "d"])
        #expect(try #require(await box.redo()).failures.isEmpty)
        #expect(["a", "b", "c", "e"].map { box.read($0) } == ["c", "a", "b", "d"])
    }

    /// 배치 밖의 항목이 가진 이름으로는 바꾸지 않는다. 이름을 그대로 두는 항목의 자리도 비지 않는다.
    @Test func batchRenameNeverTakesNameThatStaysInUse() async throws {
        let box = try FileOperationSandbox()
        let a = try box.file("a", "A"), b = try box.file("b", "B")
        let result = await box.run(.batchRename([.init(url: a, name: "b"), .init(url: b, name: "b")]))
        #expect(!result.failures.isEmpty)
        #expect(box.read("a") == "A" && box.read("b") == "B")
    }

    /// 폴더를 가리키는 링크를 압축하면 폴더 내용이 아니라 링크가 들어간다.
    @Test func compressingSymlinkKeepsTheLink() async throws {
        let box = try FileOperationSandbox()
        try box.file("folder/inside.txt")
        let link = box.url("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "folder")
        let zip = try #require(await box.run(.compress([link])).resultURLs.first)
        let dest = try box.folder("dest")
        #expect(await box.run(.extract(zip, into: dest, newFolder: false)).failures.isEmpty)
        #expect(box.names(in: "dest") == ["link"])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: box.url("dest/link").path) == "folder")
    }

    @Test func caseOnlyRenameOfLockedFileKeepsLock() async throws {
        let box = try FileOperationSandbox()
        let file = try box.file("note.txt")
        try box.lock("note.txt")
        #expect(await box.run(.rename(file, to: "Note.txt")).failures.isEmpty)
        #expect(box.names() == ["Note.txt"])
        var info = stat()
        #expect(lstat(box.url("Note.txt").path, &info) == 0 && info.st_flags & UInt32(UF_IMMUTABLE) != 0)
    }
}
