import Foundation
import Testing
@testable import DachsniffCore

/// ExFAT과 FAT32에서는 `이름`을 만들거나, 그 이름으로 바꾸거나, 지울 때 macOS가 옆의 `._이름` 파일을 내용과 상관없이
/// 덮어쓰고 지운다. 사용자가 그런 이름으로 만든 파일을 말없이 잃지 않는지 본다. `DACHSNIFF_REALVOLUME=1`일 때만 돈다.
@Suite(.serialized, .enabled(if: RealVolumeImage.enabled)) struct RealVolumeAttributeFileTests {
    private static let formats = ["ExFAT", "MS-DOS FAT32"]

    /// 디스크 이미지 하나와 그 안의 파일을 다루는 도우미.
    private struct Disk {
        let image: RealVolumeImage
        var root: URL { URL(fileURLWithPath: image.mount, isDirectory: true) }

        init(_ fileSystem: String) throws { image = try RealVolumeImage(size: "64m", fileSystem: fileSystem) }

        func url(_ path: String) -> URL { root.appendingPathComponent(path) }
        func exists(_ path: String) -> Bool { FileSystemPrimitives.exists(url(path)) }
        func read(_ path: String) -> String? { try? String(contentsOf: url(path), encoding: .utf8) }

        /// 내용이 제 경로인 파일. `._이름`은 본 항목보다 나중에 만든다(먼저 만들면 macOS가 덮어쓴다).
        @discardableResult func file(_ path: String) throws -> URL {
            try FileManager.default.createDirectory(at: url(path).deletingLastPathComponent(), withIntermediateDirectories: true)
            unlink(url(path).path)
            try Data(path.utf8).write(to: url(path))
            return url(path)
        }

        func isIntact(_ path: String) -> Bool { read(path) == path }

        /// `a.txt` 옆에 폴더 `._a.txt`, `b.txt` 옆에 링크 `._b.txt`를 둔다.
        func putNeighbours(_ base: String) throws {
            for name in ["a.txt", "b.txt"] {
                try file(base + name)
                unlink(url(base + "._" + name).path)
            }
            try file(base + "._a.txt/속.txt")
            try FileManager.default.createSymbolicLink(atPath: url(base + "._b.txt").path, withDestinationPath: "a.txt")
        }

        func hasNeighbours(_ base: String) -> Bool {
            isIntact(base + "._a.txt/속.txt") && FileSystemPrimitives.isSymbolicLink(url(base + "._b.txt"))
        }
    }

    private func setTag(_ url: URL) throws {
        try (url as NSURL).setResourceValue(["빨간색"], forKey: .tagNamesKey)
    }

    private func hasTag(_ url: URL) -> Bool {
        (try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey]))?.tagNames == ["빨간색"]
    }

    private var merging: FileOperationOptions { FileOperationOptions(defaultConflictAction: .merge) }

    // MARK: - 이름을 붙일 때

    @Test(arguments: formats) func placingAnItemNeverOverwritesItsNeighbour(fileSystem: String) async throws {
        let disk = try Disk(fileSystem), sandbox = try FileOperationSandbox()
        let file = try sandbox.file("b.txt"), folder = try sandbox.folder("폴더/b.txt")
        let other = try disk.file("다른 이름.txt")
        try disk.file("._b.txt")
        let operations: [FileOperation] = [
            .copy([file], to: disk.root), .move([file], to: disk.root), .copy([folder], to: disk.root),
            .rename(other, to: "b.txt"), .batchRename([RenameChange(url: other, name: "b.txt")]),
            .newFile(in: disk.root, name: "b.txt", template: nil), .newFile(in: disk.root, name: "b.txt", template: file),
            .newFolder(in: disk.root, name: "b.txt"), .group([other], in: disk.root, name: "b.txt"),
        ]
        for operation in operations {
            let result = await sandbox.run(operation)
            #expect(result.failures.map(\.kind) == [.alreadyExists], "\(operation)")
            #expect(result.failures.first?.url.lastPathComponent == "._b.txt", "\(operation)")
            #expect(disk.isIntact("._b.txt") && !disk.exists("b.txt"), "\(operation)")
        }
        #expect(sandbox.exists("b.txt") && disk.isIntact("다른 이름.txt"))

        // 주인 없이 남은 속성 파일은 흔하다. 막지 않는다.
        try setTag(disk.file("c.txt"))
        let attributes = try Data(contentsOf: disk.url("._c.txt"))
        for contents in [attributes, Data()] {
            unlink(disk.url("._b.txt").path)
            try contents.write(to: disk.url("._b.txt"))
            #expect(await sandbox.run(.copy([file], to: disk.root)).failures.isEmpty)
            #expect(disk.read("b.txt") == "내용" && !hasTag(disk.url("b.txt")))
            unlink(disk.url("b.txt").path)
        }
    }

    // MARK: - 함께 골랐을 때

    @Test(arguments: formats) func neighboursSelectedTogetherStayTogether(fileSystem: String) async throws {
        let disk = try Disk(fileSystem), sandbox = try FileOperationSandbox()
        try FileManager.default.createDirectory(at: disk.url("안"), withIntermediateDirectories: true)
        for name in ["보통.txt", "태그.txt"] { try disk.file(name) }
        try setTag(disk.url("태그.txt"))
        try disk.file("._보통.txt")
        let both = ["._보통.txt", "보통.txt", "._태그.txt", "태그.txt"].map(disk.url)
        func isWhole(_ folder: String) -> Bool {
            disk.read(folder + "보통.txt") == "보통.txt" && disk.read(folder + "._보통.txt") == "._보통.txt" && hasTag(disk.url(folder + "태그.txt"))
        }
        #expect(isWhole(""))

        // 같은 디스크 안에서는 이름만 바꾸므로 macOS가 함께 옮긴다.
        #expect(await sandbox.run(.move(both, to: disk.url("안"))).failures.isEmpty)
        #expect(isWhole("안/") && !disk.exists("._보통.txt"))
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(isWhole(""))
        #expect(await sandbox.run(.group(both, in: disk.root, name: "묶음")).failures.isEmpty)
        #expect(isWhole("묶음/") && !disk.exists("보통.txt"))
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(isWhole("") && !disk.exists("묶음"))
        #expect(await sandbox.run(.moveToTrash(both)).failures.isEmpty)
        #expect(both.allSatisfy { !FileSystemPrimitives.exists($0) })
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(isWhole(""))

        // 사본은 속성이 새로 생기는 자리라 보통 파일을 둘 수 없다.
        let copied = await sandbox.run(.copy(both, to: disk.url("안")))
        #expect(copied.failures.map(\.kind) == [.attributeFilesLeftOut(1)])
        #expect(disk.read("안/보통.txt") == "보통.txt" && hasTag(disk.url("안/태그.txt")) && isWhole(""))
        #expect(await sandbox.run(.duplicate(both)).failures.map(\.kind) == [.attributeFilesLeftOut(1)])
        #expect(disk.read("보통 복사본.txt") == "보통.txt" && hasTag(disk.url("태그 복사본.txt")) && isWhole(""))

        // 같은 규칙의 다른 디스크로 옮기면 둘을 함께 둘 수 없다. 둘 다 원본에 남긴다.
        let second = try Disk("ExFAT")
        let moved = await sandbox.run(.move(both, to: second.root))
        #expect(Set(moved.failures.map(\.url.lastPathComponent)) == ["._보통.txt", "보통.txt"])
        #expect(moved.failures.contains { $0.kind == .wouldDeleteCompanion })
        #expect(disk.isIntact("보통.txt") && disk.isIntact("._보통.txt") && !second.exists("보통.txt"))
        #expect(hasTag(second.url("태그.txt")) && !disk.exists("태그.txt"))
    }

    /// macOS는 폴더와 링크인 `._이름`을 함께 옮기지 않고, 먼저 옮겨 두면 본 항목이 들어오면서 지운다.
    @Test(arguments: formats) func neighboursThatAreNotFilesStayWhereTheyAre(fileSystem: String) async throws {
        let disk = try Disk(fileSystem), sandbox = try FileOperationSandbox()
        try FileManager.default.createDirectory(at: disk.url("안"), withIntermediateDirectories: true)
        for base in ["이동/", "휴지통/"] {
            try disk.putNeighbours(base)
            let all = ["a.txt", "._a.txt", "b.txt", "._b.txt"].map { disk.url(base + $0) }
            let result = await sandbox.run(base == "이동/" ? .move(all, to: disk.url("안")) : .moveToTrash(all))
            #expect(result.failures.map(\.kind) == [.attributeFilesLeftOut(2)], "\(base)")
            #expect(!disk.exists(base + "a.txt") && !disk.exists(base + "b.txt") && disk.hasNeighbours(base), "\(base)")
        }
    }

    /// 대소문자를 구분하는 볼륨에는 `a.txt`와 `._A.TXT`가 따로 있지만, 이 형식에서는 짝이 되어 하나만 담긴다.
    @Test(arguments: formats) func aNeighbourThatDiffersInCaseStaysAtTheSource(fileSystem: String) async throws {
        let disk = try Disk(fileSystem), source = try Disk("Case-sensitive APFS"), sandbox = try FileOperationSandbox()
        // 폴더마다 목록의 순서가 달라 어느 쪽이 먼저 복사될지 모른다.
        let names = ["a", "b", "c", "d", "e", "합칠 것"]
        for name in names {
            try source.file("\(name)/\(name)x.txt")
            try source.file("\(name)/._\(name)X.TXT")
            try source.file("\(name)/._혼자.txt")
        }
        try disk.file("합칠 것/기존.txt")
        let result = await sandbox.run(.move(names.map(source.url), to: disk.root), options: merging)
        #expect(result.failures.map(\.kind) == names.map { _ in .attributeFilesLeftOut(1) })
        #expect(result.progress.completedItems == result.progress.totalItems)
        for name in names {
            #expect(source.isIntact("\(name)/._\(name)X.TXT"), "\(name)")
            #expect(disk.isIntact("\(name)/\(name)x.txt") && disk.isIntact("\(name)/._혼자.txt"), "\(name)")
        }
    }

    /// 잠시 치운 항목을 되돌릴 수 없으면 숨김 이름으로 남는다. 치우기 전에 멈춘다.
    @Test(arguments: formats) func nothingIsSetAsideThatCannotReturn(fileSystem: String) async throws {
        let disk = try Disk(fileSystem), sandbox = try FileOperationSandbox()
        let replacing = FileOperationOptions(defaultConflictAction: .replace)
        for base in ["원본/", "대상/", "빈 곳/"] { try disk.putNeighbours(base) }
        for name in ["a.txt", "b.txt"] { try FileManager.default.removeItem(at: disk.url("빈 곳/" + name)) }
        try disk.file("밖/a.txt")
        try disk.file("밖/b.txt")
        let source = disk.url("원본"), home = try sandbox.folder("home")
        let operations: [FileOperation] = ["a.txt", "b.txt"].flatMap { name -> [FileOperation] in [
            .move([source.appendingPathComponent(name)], to: home),
            .move([source.appendingPathComponent(name)], to: disk.url("대상")),
            .move([disk.url("밖/" + name)], to: disk.url("대상")), .copy([disk.url("밖/" + name)], to: disk.url("대상")),
            .move([disk.url("밖/" + name)], to: disk.url("빈 곳")),
            .batchRename([
                RenameChange(url: source.appendingPathComponent(name), name: "c.txt"),
                RenameChange(url: source.appendingPathComponent("c.txt"), name: name),
            ]),
            .rename(source.appendingPathComponent(name), to: name.uppercased()),
        ] }
        try disk.file("원본/c.txt")
        for operation in operations {
            let result = await sandbox.run(operation, options: replacing)
            #expect(result.failures.map(\.kind) == [.alreadyExists], "\(operation)")
            #expect(result.failures.first?.url.lastPathComponent.hasPrefix("._") == true, "\(operation)")
            for base in ["원본/", "대상/"] {
                #expect(disk.isIntact(base + "a.txt") && disk.isIntact(base + "b.txt") && disk.hasNeighbours(base), "\(operation)")
            }
            #expect(disk.isIntact("원본/c.txt") && disk.isIntact("밖/a.txt") && disk.isIntact("밖/b.txt"), "\(operation)")
            #expect(disk.hasNeighbours("빈 곳/") && !disk.exists("빈 곳/a.txt") && !disk.exists("빈 곳/b.txt"), "\(operation)")
        }
    }

    /// 본 항목이 없는 `._이름` 파일도 이 디스크를 드나들 수 있다. 임시 이름을 바꿀 때 macOS가 `._._이름` 파일을 남긴다.
    @Test(arguments: formats) func aFileWithoutItsOwnerCanComeAndGo(fileSystem: String) async throws {
        let disk = try Disk(fileSystem), second = try Disk("ExFAT"), sandbox = try FileOperationSandbox()
        let file = try sandbox.file("._혼자.txt", "메모")
        #expect(await sandbox.run(.move([file], to: disk.root)).failures.isEmpty)
        #expect(disk.read("._혼자.txt") == "메모" && !sandbox.exists("._혼자.txt"))
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(sandbox.read("._혼자.txt") == "메모" && !disk.exists("._혼자.txt"))

        try sandbox.file("폴더/._혼자.txt", "메모")
        try FileManager.default.createDirectory(at: disk.url("폴더"), withIntermediateDirectories: true)
        #expect(await sandbox.run(.copy([sandbox.url("폴더")], to: disk.root), options: merging).failures.isEmpty)
        #expect(await sandbox.run(.move([disk.url("폴더")], to: second.root)).failures.isEmpty)
        #expect(second.read("폴더/._혼자.txt") == "메모" && !disk.exists("폴더"))
        try sandbox.folder("home")
        #expect(await sandbox.run(.move([second.url("폴더")], to: sandbox.url("home"))).failures.isEmpty)
        #expect(sandbox.read("home/폴더/._혼자.txt") == "메모" && !sandbox.exists("home/폴더/._._혼자.txt"))
    }

    // MARK: - 폴더를 합칠 때

    @Test(arguments: formats) func mergingNeverDeletesFilesSilently(fileSystem: String) async throws {
        let disk = try Disk(fileSystem), sandbox = try FileOperationSandbox()
        func fill(_ write: (String) throws -> URL, _ base: String) throws {
            for path in ["a.txt", "하위/b.txt", "c.txt", "._a.txt", "하위/._b.txt"] { _ = try write(base + path) }
            try setTag(write(base + "c.txt"))
        }

        // 내장 → 디스크. 담지 못하는 파일은 폴더와 함께 원본에 남는다.
        try fill({ try sandbox.file($0, $0) }, "사진/")
        for folder in ["사진/하위", "그림/하위", "묶음/하위"] {
            try FileManager.default.createDirectory(at: disk.url(folder), withIntermediateDirectories: true)
        }
        let toDisk = await sandbox.run(.move([sandbox.url("사진")], to: disk.root), options: merging)
        #expect(toDisk.failures.map(\.kind) == [.attributeFilesLeftOut(1), .attributeFilesLeftOut(1)])
        #expect(disk.isIntact("사진/a.txt") && disk.isIntact("사진/하위/b.txt") && hasTag(disk.url("사진/c.txt")))
        #expect(sandbox.read("사진/._a.txt") == "사진/._a.txt" && sandbox.read("사진/하위/._b.txt") == "사진/하위/._b.txt")

        // 디스크 → 내장. 보통 파일도 옮기고, 속성이 든 파일은 본 항목을 따라간다.
        try fill(disk.file, "그림/")
        try sandbox.folder("home/그림/하위")
        let toHome = await sandbox.run(.move([disk.url("그림")], to: sandbox.url("home")), options: merging)
        #expect(toHome.failures.isEmpty && !disk.exists("그림"))
        for path in ["그림/a.txt", "그림/하위/b.txt", "그림/._a.txt", "그림/하위/._b.txt"] {
            #expect(sandbox.read("home/" + path) == path)
        }
        #expect(hasTag(sandbox.url("home/그림/c.txt")) && !sandbox.exists("home/그림/._c.txt"))

        // 디스크 안에서.
        try fill(disk.file, "묶음/")
        try FileManager.default.createDirectory(at: disk.url("안/묶음/하위"), withIntermediateDirectories: true)
        #expect(await sandbox.run(.move([disk.url("묶음")], to: disk.url("안")), options: merging).failures.isEmpty)
        #expect(!disk.exists("묶음") && hasTag(disk.url("안/묶음/c.txt")))
        #expect(disk.read("안/묶음/._a.txt") == "묶음/._a.txt" && disk.read("안/묶음/하위/._b.txt") == "묶음/하위/._b.txt")

        // 합친 폴더를 지우면 폴더 옆의 파일도 지워진다. 그럴 때는 합치지 않는다.
        try disk.file("앨범/a.txt")
        try disk.file("._앨범")
        try sandbox.folder("home/앨범")
        let refused = await sandbox.run(.move([disk.url("앨범")], to: sandbox.url("home")), options: merging)
        #expect(refused.failures.map(\.kind) == [.wouldDeleteCompanion])
        #expect(disk.isIntact("앨범/a.txt") && disk.isIntact("._앨범") && !sandbox.exists("home/앨범/a.txt"))
    }
}
