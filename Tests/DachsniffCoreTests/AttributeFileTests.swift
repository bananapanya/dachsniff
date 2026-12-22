import Foundation
import Testing
@testable import DachsniffCore

/// 본 항목 옆의 `._이름` 파일. 확장 속성을 저장하지 못하는 볼륨(ExFAT·FAT32)은 본 항목과 다른 내용의 이 파일을 함께 담지 못한다.
/// 실제 볼륨에서의 점검은 `RealVolumeFileOperationTests`에 있다.
@Suite struct AttributeFileTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    /// `owner`의 속성을 `._이름` 파일로 만든다. 그런 볼륨에서 온 폴더에 남는 찌꺼기와 같다.
    @discardableResult
    private func pack(_ owner: URL) throws -> URL {
        let file = owner.deletingLastPathComponent().appendingPathComponent("._" + owner.lastPathComponent)
        try #require(copyfile(owner.path, file.path, nil, copyfile_flags_t(COPYFILE_PACK | COPYFILE_XATTR)) == 0)
        return file
    }

    /// `path` 아래를 확장 속성을 저장하지 못하는 다른 볼륨으로 본다.
    private func options(attributeFilesIn path: URL) -> FileOperationOptions {
        var options = FileOperationOptions()
        options.tuning.forcesCrossVolumeMoves = true
        options.tuning.usesAttributeFiles = { $0.hasPrefix(path.path) }
        return options
    }

    // MARK: - 없어져도 되는 파일인지

    @Test func copyOfOwnersAttributesIsRedundant() throws {
        let owner = try sandbox.file("a.txt")
        try ExtendedAttributes.write(Data("1".utf8), name: "com.example.first", at: owner)
        try ExtendedAttributes.write(Data("2".utf8), name: ExtendedAttributes.lastUsedDate, at: owner)
        let file = try pack(owner)
        #expect(AttributeFile.hasName(file) && !AttributeFile.hasName(owner))
        #expect(AttributeFile.owner(of: file).path == owner.path)
        #expect(AttributeFile.isRedundant(file, owner: owner))

        // 본 항목에 속성이 늘거나 연 날이 바뀌어도 잃을 것은 없다.
        try ExtendedAttributes.write(Data("3".utf8), name: "com.example.second", at: owner)
        try ExtendedAttributes.write(Data("4".utf8), name: ExtendedAttributes.lastUsedDate, at: owner)
        #expect(AttributeFile.isRedundant(file, owner: owner))

        try ExtendedAttributes.write(Data("바뀜".utf8), name: "com.example.first", at: owner)
        #expect(!AttributeFile.isRedundant(file, owner: owner))
    }

    /// 옛 글꼴처럼 내용이 모두 리소스 포크에 있는 파일을 다른 도구로 풀면 본 항목은 비고 `._` 파일에만 내용이 있다.
    @Test func resourceForkMissingFromOwnerIsNotRedundant() throws {
        let owner = try sandbox.file("font", "")
        try ExtendedAttributes.write(Data(repeating: 7, count: 3_000), name: "com.apple.ResourceFork", at: owner)
        let file = try pack(owner)
        #expect(AttributeFile.isRedundant(file, owner: owner))
        try ExtendedAttributes.remove("com.apple.ResourceFork", at: owner)
        #expect(!AttributeFile.isRedundant(file, owner: owner))
    }

    @Test func ordinaryAndDamagedFilesAreNotRedundant() throws {
        let owner = try sandbox.file("a.txt")
        try ExtendedAttributes.write(Data("1".utf8), name: "com.example.first", at: owner)
        let file = try pack(owner), whole = try Data(contentsOf: file)
        #expect(AttributeFile.companion(of: owner).path == file.path)
        #expect(AttributeFile.isWrittenBySystem(file))
        // 빈 파일에는 잃을 것이 없다. 뒤가 조금이라도 잘리면 macOS도 속성을 읽지 못해 본 항목을 따라가지 않는다.
        for (contents, fromSystem) in [(Data(), true), (whole.dropLast(), false), (whole.prefix(60), false),
                                       (whole.prefix(10), false), (Data("사용자 메모".utf8), false)] {
            try contents.write(to: file)
            #expect(!AttributeFile.isRedundant(file, owner: owner), "\(contents.count)바이트")
            #expect(AttributeFile.isWrittenBySystem(file) == fromSystem, "\(contents.count)바이트")
        }
        #expect(!AttributeFile.isWrittenBySystem(sandbox.url("없음")))
    }

    // MARK: - 옮기기와 복사

    @Test func moveKeepsSourceWhenTargetCannotHoldAFile() async throws {
        for name in ["a.txt", "b.txt"] {
            try ExtendedAttributes.write(Data("1".utf8), name: "com.example.first", at: sandbox.file("src/사진/" + name, name))
        }
        try sandbox.file("src/사진/._a.txt", "사용자 메모")
        try pack(sandbox.url("src/사진/b.txt"))
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([sandbox.url("src/사진")], to: dest), options: options(attributeFilesIn: dest))

        #expect(result.failures.map(\.kind) == [.attributeFilesLeftOut(1)])
        #expect(result.failures.first?.url.lastPathComponent == "._a.txt")
        #expect(result.failures.first?.message.contains("그대로 두었습니다") == true)
        #expect(result.retry == nil && result.completedMoveSources.isEmpty)
        #expect(result.progress.completedItems == result.progress.totalItems)
        #expect(result.progress.completedBytes == result.progress.totalBytes)
        #expect(sandbox.names(in: "dest/사진") == ["a.txt", "b.txt"])
        #expect(!sandbox.exists("dest/사진/._a.txt") && !sandbox.exists("dest/사진/._b.txt"))
        #expect(sandbox.read("src/사진/._a.txt") == "사용자 메모")
        #expect(sandbox.names(in: "src/사진") == ["a.txt", "b.txt"])

        // 사본만 생긴 것이라 되돌리면 사본만 치운다.
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(!sandbox.exists("dest/사진"))
        #expect(sandbox.names(in: "src/사진") == ["a.txt", "b.txt"])
    }

    @Test func moveIgnoresCopiesOfAttributes() async throws {
        try ExtendedAttributes.write(Data("1".utf8), name: "com.example.first", at: sandbox.file("src/사진/b.txt"))
        try pack(sandbox.url("src/사진/b.txt"))
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.move([sandbox.url("src/사진")], to: dest), options: options(attributeFilesIn: dest))

        #expect(result.failures.isEmpty)
        #expect(!sandbox.exists("src/사진") && !sandbox.exists("dest/사진/._b.txt"))
        #expect(ExtendedAttributes.read("com.example.first", at: sandbox.url("dest/사진/b.txt")) == Data("1".utf8))
    }

    /// 다른 볼륨에서는 이름만 그럴 뿐 보통 파일이다. 합계에 없는 파일이라 진행률이 전체를 넘지 않아야 한다.
    @Test func copiesThemAsOrdinaryFilesElsewhere() async throws {
        try sandbox.file("src/사진/a.txt")
        try sandbox.file("src/사진/._a.txt", "사용자 메모")
        try sandbox.file("src/사진/._혼자.txt", "본 항목 없음")
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([sandbox.url("src/사진")], to: dest))

        #expect(result.failures.isEmpty)
        #expect(sandbox.read("dest/사진/._a.txt") == "사용자 메모")
        #expect(sandbox.read("dest/사진/._혼자.txt") == "본 항목 없음")
        #expect(result.progress.completedItems == result.progress.totalItems)
        #expect(result.progress.completedBytes == result.progress.totalBytes)
    }

    // MARK: - 본 항목과 함께 골랐을 때

    /// 대소문자를 구분하는 볼륨에는 `._A`와 `._a`가 함께 있을 수 있다. 짝을 찾다가 빠뜨리면 옮기지 않고도 끝났다고 알리게 된다.
    @Test(arguments: [
        ["A.txt", "a.txt", "._A.txt", "._a.txt"], ["._a.txt", "._A.txt", "a.txt", "A.txt"],
        ["A.txt", "._A.txt", "._a.txt"], ["._a.txt", "A.txt", "._A.txt"], ["._a", "._A", "A", "._._A", "._._a"],
    ])
    func pairingKeepsEveryItem(names: [String]) {
        let folder = URL(fileURLWithPath: "/tmp/pairs", isDirectory: true)
        let (order, companions) = FileOperationEngine.paired(names.map(folder.appendingPathComponent))
        let result = order.map(\.lastPathComponent)
        #expect(result.sorted() == names.sorted())
        for name in names where names.contains("._" + name) {
            #expect(result.firstIndex(of: "._" + name) == result.firstIndex(of: name).map { $0 - 1 })
            #expect(companions.contains(folder.appendingPathComponent("._" + name).path))
        }
    }

    @Test func companionsComeRightBeforeTheirOwner() {
        let urls = ["b", "a", "._a", "._._a", "._c", "._B"].map { URL(fileURLWithPath: "/tmp/" + $0) }
        let (order, companions) = FileOperationEngine.paired(urls)
        #expect(order.map(\.lastPathComponent) == ["._B", "b", "._._a", "._a", "a", "._c"])
        #expect(companions == ["/tmp/._B", "/tmp/._._a", "/tmp/._a"])
    }

    /// 확장 속성을 저장하지 못하는 볼륨에서는 본 항목을 지우면 이 파일도 지워진다.
    @Test func moveNeverDeletesAFileItDidNotMove() async throws {
        let owner = try sandbox.file("src/a.txt"), file = try sandbox.file("src/._a.txt", "사용자 메모")
        let dest = try sandbox.folder("dest"), options = options(attributeFilesIn: sandbox.url("src"))

        let alone = await sandbox.run(.move([owner], to: dest), options: options)
        #expect(alone.failures.map(\.kind) == [.wouldDeleteCompanion])
        #expect(alone.failures.first?.message.contains("“._a.txt”") == true)
        #expect(sandbox.exists("src/a.txt") && sandbox.read("src/._a.txt") == "사용자 메모" && !sandbox.exists("dest/a.txt"))

        let both = await sandbox.run(.move([owner, file], to: dest), options: options)
        #expect(both.failures.isEmpty && both.completedMoveSources.count == 2)
        #expect(sandbox.exists("dest/a.txt") && sandbox.read("dest/._a.txt") == "사용자 메모")
    }

    @Test(arguments: [FileOperationKind.copy, .move])
    func attributesTravelWithTheirOwner(kind: FileOperationKind) async throws {
        let owner = try sandbox.file("src/a.txt")
        try ExtendedAttributes.write(Data("1".utf8), name: "com.example.first", at: owner)
        let file = try pack(owner)
        let dest = try sandbox.folder("dest")
        let operation: FileOperation = kind == .move ? .move([file, owner], to: dest) : .copy([file, owner], to: dest)

        let result = await sandbox.run(operation, options: options(attributeFilesIn: sandbox.url("src")))

        #expect(result.failures.isEmpty)
        #expect(result.resultURLs.map(\.lastPathComponent) == ["a.txt"])
        #expect(!sandbox.exists("dest/._a.txt"))
        #expect(result.completedMoveSources.count == (kind == .move ? 2 : 0))
        #expect(result.progress.completedItems == result.progress.totalItems)
        #expect(result.progress.completedBytes == result.progress.totalBytes)
    }

    // MARK: - 폴더 합치기

    /// FileManager는 이 파일을 보여 주지 않고, `rmdir`은 이 파일만 남은 폴더를 파일째 지운다.
    @Test(arguments: [FileOperationKind.copy, .move], [false, true])
    func mergingTakesThemAlong(kind: FileOperationKind, crossVolume: Bool) async throws {
        // FileManager는 이런 이름의 파일만 감춘다. 폴더와 링크는 보여 주므로 두 번 옮기지 않아야 한다.
        let paths = ["a.txt", "._a.txt", "._혼자.txt", "하위/b.txt", "하위/._b.txt", "._하위/c.txt", "._폴더/._d.txt"]
        for path in paths { try sandbox.file("src/사진/" + path, path) }
        try FileManager.default.createSymbolicLink(atPath: sandbox.url("src/사진/._링크").path, withDestinationPath: "a.txt")
        try sandbox.file("dest/사진/하위/c.txt")
        let source = sandbox.url("src/사진"), dest = sandbox.url("dest")
        var options = crossVolume ? FileOperationOptions.crossVolume : FileOperationOptions()
        options.defaultConflictAction = .merge

        let result = await sandbox.run(kind == .move ? .move([source], to: dest) : .copy([source], to: dest), options: options)

        #expect(result.failures.isEmpty)
        #expect(sandbox.exists("src/사진") == (kind == .copy))
        for path in paths { #expect(sandbox.read("dest/사진/" + path) == path) }
        #expect(sandbox.read("dest/사진/._링크") == "a.txt")
        #expect(sandbox.names(in: "dest/사진").sorted() == ["._링크", "._폴더", "._하위", "a.txt", "하위"])
        if kind == .copy || crossVolume {
            #expect(result.progress.completedItems == result.progress.totalItems)
            #expect(result.progress.completedBytes == result.progress.totalBytes)
        }

        #expect(await sandbox.undo()?.failures.isEmpty == true)
        for path in paths { #expect(sandbox.read("src/사진/" + path) == path && !sandbox.exists("dest/사진/" + path)) }
    }

    @Test func mergingKeepsWhatTheTargetCannotHold() async throws {
        for name in ["a.txt", "b.txt"] {
            try ExtendedAttributes.write(Data("1".utf8), name: "com.example.first", at: sandbox.file("src/사진/" + name))
        }
        try sandbox.file("src/사진/._a.txt", "사용자 메모")
        try pack(sandbox.url("src/사진/b.txt"))
        // 폴더와 링크는 FileManager로 센 합계에 든다. 두고 와도 진행률은 끝까지 가야 한다.
        for name in ["c.txt", "d.txt", "._c.txt/속.txt"] { try sandbox.file("src/사진/" + name) }
        try FileManager.default.createSymbolicLink(atPath: sandbox.url("src/사진/._d.txt").path, withDestinationPath: "a.txt")
        try sandbox.folder("dest/사진")
        var options = options(attributeFilesIn: sandbox.url("dest"))
        options.defaultConflictAction = .merge

        let result = await sandbox.run(.move([sandbox.url("src/사진")], to: sandbox.url("dest")), options: options)
        #expect(result.failures.map(\.kind) == [.attributeFilesLeftOut(3)])
        #expect(sandbox.names(in: "dest/사진") == ["a.txt", "b.txt", "c.txt", "d.txt"])
        #expect(sandbox.read("src/사진/._a.txt") == "사용자 메모")
        #expect(sandbox.names(in: "src/사진") == ["._c.txt", "._d.txt"])
        #expect(result.progress.completedItems == result.progress.totalItems)
        #expect(result.progress.completedBytes == result.progress.totalBytes)

        // 본 항목의 속성만 든 파일은 남길 까닭이 없다. 폴더와 함께 치운다.
        try ExtendedAttributes.write(Data("1".utf8), name: "com.example.first", at: sandbox.file("src/그림/c.txt"))
        try pack(sandbox.url("src/그림/c.txt"))
        try sandbox.folder("dest/그림")
        #expect(await sandbox.run(.move([sandbox.url("src/그림")], to: sandbox.url("dest")), options: options).failures.isEmpty)
        #expect(!sandbox.exists("src/그림") && sandbox.names(in: "dest/그림") == ["c.txt"])
    }

    @Test func undoKeepsAFolderThatHoldsOnlySuchAFile() async throws {
        let file = try sandbox.file("a.txt")
        #expect(await sandbox.run(.group([file], in: sandbox.root, name: "묶음")).failures.isEmpty)
        try sandbox.file("묶음/._메모", "사용자 메모")
        #expect(await sandbox.undo()?.failures.map(\.kind) == [.alreadyExists])
        #expect(sandbox.read("묶음/._메모") == "사용자 메모" && sandbox.exists("a.txt"))
    }
}
