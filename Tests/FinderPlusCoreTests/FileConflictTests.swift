import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class FileConflictTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    private func options(_ resolver: ScriptedResolver) -> FileOperationOptions {
        FileOperationOptions(conflictResolver: resolver.resolver)
    }

    /// src/a.txt("새것") → dest/a.txt("헌것")
    private func makeFileConflict() throws -> (source: URL, dest: URL) {
        let source = try sandbox.file("src/a.txt", "새것")
        try sandbox.file("dest/a.txt", "헌것")
        return (source, sandbox.url("dest"))
    }

    // MARK: - 답 하나씩

    @Test func replaceTrashesExistingItem() async throws {
        let (source, dest) = try makeFileConflict()
        let resolver = ScriptedResolver([ConflictResolution(.replace)])

        let result = await sandbox.run(.copy([source], to: dest), options: options(resolver))

        #expect(sandbox.read("dest/a.txt") == "새것")
        #expect(sandbox.names(in: "dest") == ["a.txt"])
        let conflict = try #require(resolver.conflicts.first)
        #expect(conflict.existing == dest.appendingPathComponent("a.txt"))
        #expect(!conflict.canMerge)
        guard case .trashed(let original, let trashURL) = result.record.effects.first else {
            Issue.record("대치된 항목이 휴지통으로 가야 한다")
            return
        }
        #expect(original == dest.appendingPathComponent("a.txt"))
        #expect(String(decoding: try Data(contentsOf: trashURL), as: UTF8.self) == "헌것")
    }

    @Test func skipLeavesExistingItem() async throws {
        let (source, dest) = try makeFileConflict()
        let resolver = ScriptedResolver([ConflictResolution(.skip)])

        let result = await sandbox.run(.copy([source], to: dest), options: options(resolver))

        #expect(sandbox.read("dest/a.txt") == "헌것")
        #expect(result.resultURLs.isEmpty)
        #expect(result.record.effects.isEmpty)
    }

    @Test func keepBothUsesNumberedName() async throws {
        let (source, dest) = try makeFileConflict()
        let resolver = ScriptedResolver([ConflictResolution(.keepBoth)])

        let result = await sandbox.run(.copy([source], to: dest), options: options(resolver))

        #expect(sandbox.read("dest/a 2.txt") == "새것")
        #expect(result.resultURLs.map(\.lastPathComponent) == ["a 2.txt"])
    }

    @Test func stopEndsOperationKeepingFinishedItems() async throws {
        let first = try sandbox.file("src/1.txt")
        let (second, dest) = try makeFileConflict()
        let third = try sandbox.file("src/3.txt")
        let resolver = ScriptedResolver([ConflictResolution(.stop)])

        let result = await sandbox.run(.copy([first, second, third], to: dest), options: options(resolver))

        #expect(result.outcome == .stopped)
        #expect(sandbox.names(in: "dest") == ["1.txt", "a.txt"])
        #expect(result.record.effects == [.created(dest.appendingPathComponent("1.txt"))])
    }

    @Test func defaultPolicyAppliesWithoutResolver() async throws {
        let (source, dest) = try makeFileConflict()

        let keepBoth = await sandbox.run(.copy([source], to: dest))
        let replace = await sandbox.run(
            .copy([source], to: dest),
            options: FileOperationOptions(defaultConflictAction: .replace)
        )

        #expect(keepBoth.resultURLs.map(\.lastPathComponent) == ["a 2.txt"])
        #expect(replace.resultURLs.map(\.lastPathComponent) == ["a.txt"])
        #expect(sandbox.read("dest/a.txt") == "새것")
    }

    // MARK: - 모두에 적용

    @Test func applyToAllAnswersRemainingConflicts() async throws {
        for name in ["a", "b", "c"] {
            try sandbox.file("src/\(name).txt", "새것")
            try sandbox.file("dest/\(name).txt", "헌것")
        }
        let sources = ["a", "b", "c"].map { sandbox.url("src/\($0).txt") }
        let resolver = ScriptedResolver([ConflictResolution(.replace, applyToAll: true)])

        let result = await sandbox.run(.copy(sources, to: sandbox.url("dest")), options: options(resolver))

        #expect(resolver.askedCount == 1)
        #expect(result.failures.isEmpty)
        #expect(["a", "b", "c"].allSatisfy { sandbox.read("dest/\($0).txt") == "새것" })
    }

    @Test func applyToAllMergeOnlyCoversFolders() async throws {
        try sandbox.file("src/f1/x.txt")
        try sandbox.file("src/f2/y.txt")
        try sandbox.file("src/z.txt", "새것")
        try sandbox.folder("dest/f1")
        try sandbox.folder("dest/f2")
        try sandbox.file("dest/z.txt", "헌것")
        let sources = ["f1", "f2", "z.txt"].map { sandbox.url("src/\($0)") }
        let resolver = ScriptedResolver([ConflictResolution(.merge, applyToAll: true), ConflictResolution(.skip)])

        _ = await sandbox.run(.copy(sources, to: sandbox.url("dest")), options: options(resolver))

        #expect(resolver.askedCount == 2)
        #expect(resolver.conflicts.last?.existing.lastPathComponent == "z.txt")
        #expect(sandbox.exists("dest/f1/x.txt"))
        #expect(sandbox.exists("dest/f2/y.txt"))
        #expect(sandbox.read("dest/z.txt") == "헌것")
    }

    // MARK: - 병합

    @Test func mergeCopiesFolderContentsAndAsksForInnerConflicts() async throws {
        try sandbox.file("src/f/new.txt", "새것")
        try sandbox.file("src/f/same.txt", "새것")
        try sandbox.file("dest/f/old.txt", "헌것")
        try sandbox.file("dest/f/same.txt", "헌것")
        let resolver = ScriptedResolver([ConflictResolution(.merge), ConflictResolution(.replace)])

        let result = await sandbox.run(.copy([sandbox.url("src/f")], to: sandbox.url("dest")), options: options(resolver))

        #expect(resolver.conflicts.first?.canMerge == true)
        #expect(sandbox.names(in: "dest/f") == ["new.txt", "old.txt", "same.txt"])
        #expect(sandbox.read("dest/f/same.txt") == "새것")
        #expect(result.resultURLs == [sandbox.url("dest/f")])
        #expect(sandbox.exists("src/f/new.txt"))
    }

    @Test func mergeMoveRemovesEmptiedSourceFolder() async throws {
        try sandbox.file("src/f/new.txt")
        try sandbox.file("dest/f/old.txt")
        let resolver = ScriptedResolver([ConflictResolution(.merge)])

        let result = await sandbox.run(.move([sandbox.url("src/f")], to: sandbox.url("dest")), options: options(resolver))

        #expect(!sandbox.exists("src/f"))
        #expect(sandbox.names(in: "dest/f") == ["new.txt", "old.txt"])
        #expect(result.record.effects.last == .removedEmptyFolder(sandbox.url("src/f")))
    }

    @Test func mergeOnFileConflictFallsBackToKeepBoth() async throws {
        let (source, dest) = try makeFileConflict()

        let result = await sandbox.run(.copy([source], to: dest), options: FileOperationOptions(defaultConflictAction: .merge))

        #expect(result.resultURLs.map(\.lastPathComponent) == ["a 2.txt"])
    }

    // MARK: - 방어

    @Test func cannotReplaceFolderWithItsOwnChild() async throws {
        // p/x/x 를 p 로 옮기면 p/x 와 겹친다. p/x 를 대치하면 원본까지 지워지므로 막는다.
        try sandbox.file("x/x/inner.txt")
        let resolver = ScriptedResolver([ConflictResolution(.replace)])

        let result = await sandbox.run(.move([sandbox.url("x/x")], to: sandbox.root), options: options(resolver))

        #expect(resolver.conflicts.first?.canReplace == false)
        #expect(result.failures.map(\.kind) == [.replacingAncestor])
        #expect(sandbox.exists("x/x/inner.txt"))
    }
}
