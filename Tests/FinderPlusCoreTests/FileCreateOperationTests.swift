import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class FileCreateOperationTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    // MARK: - 이름 변경

    @Test func renamesItem() async throws {
        let file = try sandbox.file("a.txt")

        let result = await sandbox.run(.rename(file, to: "b.txt"))

        #expect(sandbox.names() == ["b.txt"])
        #expect(result.resultURLs == [sandbox.url("b.txt")])
        #expect(result.record.effects == [.moved(from: file, to: sandbox.url("b.txt"))])
    }

    @Test func renameChangesCaseOnly() async throws {
        let file = try sandbox.file("a.txt")

        _ = await sandbox.run(.rename(file, to: "A.txt"))

        #expect(sandbox.names() == ["A.txt"])
    }

    @Test func renameRejectsInvalidOrTakenNames() async throws {
        let file = try sandbox.file("a.txt")
        try sandbox.file("b.txt")

        let taken = await sandbox.run(.rename(file, to: "b.txt"))
        let slash = await sandbox.run(.rename(file, to: "x/y"))

        #expect(taken.failures.map(\.kind) == [.invalidName(.alreadyExists("b.txt"))])
        #expect(slash.failures.map(\.kind) == [.invalidName(.containsSlash)])
        #expect(sandbox.names() == ["a.txt", "b.txt"])
    }

    // MARK: - 새 폴더

    @Test func newFolderUsesUntitledSequence() async throws {
        let first = await sandbox.run(.newFolder(in: sandbox.root, name: nil))
        let second = await sandbox.run(.newFolder(in: sandbox.root, name: nil))
        let named = await sandbox.run(.newFolder(in: sandbox.root, name: "자료"))

        #expect(first.resultURLs.map(\.lastPathComponent) == ["무제 폴더"])
        #expect(second.resultURLs.map(\.lastPathComponent) == ["무제 폴더 2"])
        #expect(named.resultURLs.map(\.lastPathComponent) == ["자료"])
        #expect(FileSystemPrimitives.isDirectory(sandbox.url("무제 폴더 2")))
    }

    // MARK: - 가상본

    @Test func makesFinderAliasNotSymlink() async throws {
        let file = try sandbox.file("a.txt")

        let first = await sandbox.run(.makeAlias([file], in: nil))
        let second = await sandbox.run(.makeAlias([file], in: nil))

        let alias = try #require(first.resultURLs.first)
        #expect(alias.lastPathComponent == "a.txt 가상본")
        #expect(second.resultURLs.map(\.lastPathComponent) == ["a.txt 가상본 2"])
        let values = try alias.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey])
        #expect(values.isAliasFile == true)
        #expect(values.isSymbolicLink == false)
        let resolved = try URL(resolvingAliasFileAt: alias)
        #expect(FileSystemPrimitives.sameItem(resolved, file))
    }

    // MARK: - 압축

    @Test func compressesSingleItemWithFinderName() async throws {
        try sandbox.file("dir/a.txt", "에이")

        let result = await sandbox.run(.compress([sandbox.url("dir")]))

        #expect(result.failures.isEmpty)
        #expect(result.resultURLs.map(\.lastPathComponent) == ["dir.zip"])
        #expect(try zipEntries(sandbox.url("dir.zip")).contains("dir/a.txt"))
    }

    @Test func compressesSeveralItemsIntoArchive() async throws {
        let a = try sandbox.file("a.txt")
        let b = try sandbox.file("b.txt")
        try sandbox.file("아카이브.zip")

        let result = await sandbox.run(.compress([a, b]))

        #expect(result.resultURLs.map(\.lastPathComponent) == ["아카이브 2.zip"])
        let entries = try zipEntries(sandbox.url("아카이브 2.zip"))
        #expect(entries.contains("a.txt"))
        #expect(entries.contains("b.txt"))
        #expect(!sandbox.names().contains { $0.contains("finderplus") })
    }

    // MARK: - 휴지통

    /// 휴지통은 동시에 도는 다른 시험 프로세스와 함께 쓴다. 이름이 겹치지 않게 고유 이름을 쓰고,
    /// 되돌린 뒤 같은 휴지통 이름을 남이 차지할 수 있으므로 "휴지통 자리가 비었다"가 아니라
    /// "우리 항목이 휴지통에서 원래 자리로 왔다"를 확인한다.
    @Test func trashesAndRestores() async throws {
        let name = sandbox.uniqueName("a")
        let file = try sandbox.file(name, "에이")
        let identity = try #require(FileItemIdentity(file))

        let trashed = await sandbox.run(.moveToTrash([file]))

        #expect(!sandbox.exists(name))
        guard case .trashed(let original, let trashURL) = trashed.record.effects.first else {
            Issue.record("휴지통 효과가 있어야 한다")
            return
        }
        #expect(original == file)
        #expect(FileItemIdentity(trashURL) == identity)

        let restored = await sandbox.run(.restoreFromTrash([TrashedItem(trashURL: trashURL, originalURL: file)]))

        #expect(restored.failures.isEmpty)
        #expect(sandbox.read(name) == "에이")
        #expect(FileItemIdentity(file) == identity)
        #expect(restored.resultURLs == [file])
        #expect(FileItemIdentity(trashURL) != identity)
    }

    @Test func restoreFailsWhenOriginalPlaceIsTaken() async throws {
        let file = try sandbox.file("a.txt", "에이")
        let trashed = await sandbox.run(.moveToTrash([file]))
        guard case .trashed(_, let trashURL) = trashed.record.effects.first else { return }
        try sandbox.file("a.txt", "새것")

        let restored = await sandbox.run(.restoreFromTrash([TrashedItem(trashURL: trashURL, originalURL: file)]))

        #expect(restored.failures.map(\.kind) == [.alreadyExists])
        #expect(sandbox.read("a.txt") == "새것")
    }

    // MARK: - 도우미

    private func zipEntries(_ url: URL) throws -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        process.arguments = ["-1", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }
}
