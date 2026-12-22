import Foundation
import Testing
@testable import DachsniffCore

/// USB 디스크에 흔한 형식(ExFAT, FAT32)에서 파일 작업을 해 보는 점검. `DACHSNIFF_REALVOLUME=1`일 때만 돈다.
/// 이 형식에는 덮어쓰기를 막는 이름 바꾸기와 확장 속성이 없고, 빈 파일의 inode가 이름을 바꿀 때 달라진다.
///
/// ```bash
/// DACHSNIFF_REALVOLUME=1 swift test --filter RealVolumeFileOperationTests
/// ```
@Suite(.serialized) struct RealVolumeFileOperationTests {
    private let created = Date(timeIntervalSince1970: 1_262_304_000)

    private func setTag(_ url: URL) throws {
        try (url as NSURL).setResourceValue(["빨간색"], forKey: .tagNamesKey)
    }

    private func hasTag(_ url: URL) -> Bool {
        (try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey]))?.tagNames == ["빨간색"]
    }

    private func creationDate(_ url: URL) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.creationDate] as? Date
    }

    @Test(.enabled(if: RealVolumeImage.enabled), arguments: ["ExFAT", "MS-DOS FAT32"])
    func worksOnRemovableDiskFormats(fileSystem: String) async throws {
        let image = try RealVolumeImage(size: "64m", fileSystem: fileSystem)
        let sandbox = try FileOperationSandbox()
        let disk = URL(fileURLWithPath: image.mount, isDirectory: true)

        let free = try #require(try disk.resourceValues(forKeys: URLResourceValues.availableCapacityKeys).availableCapacity)
        #expect(free > 1_000_000)
        #expect(DiskImageVolume.isDiskImage(disk))
        #expect(!DiskImageVolume.isDiskImage(URL(fileURLWithPath: "/", isDirectory: true)))

        try sandbox.file("사진/a.txt", "에이")
        try sandbox.file("사진/하위/b.txt", "비")
        try sandbox.file("사진/빈 파일.txt", "")
        // 이 형식에 만들 수 없는 파이프가 있어도 나머지는 옮긴다.
        try sandbox.folder("파이프 든 폴더")
        #expect(mkfifo(sandbox.url("파이프 든 폴더/pipe").path, 0o644) == 0)
        #expect(await sandbox.run(.copy([sandbox.url("파이프 든 폴더")], to: disk)).failures.isEmpty)

        try setTag(sandbox.url("사진/a.txt"))
        try setTag(sandbox.url("사진/하위"))
        try FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: sandbox.url("사진/a.txt").path)

        // 내장 → 디스크. 이동했다가 되돌리고, 다시 복사한다.
        let folder = disk.appendingPathComponent("사진", isDirectory: true)
        #expect(await sandbox.run(.move([sandbox.url("사진")], to: disk)).failures.isEmpty)
        #expect(hasTag(folder.appendingPathComponent("a.txt")))
        #expect(abs(try #require(try creationDate(folder.appendingPathComponent("a.txt"))).timeIntervalSince(created)) < 3)
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(sandbox.names(in: "사진") == ["a.txt", "빈 파일.txt", "하위"])
        #expect(await sandbox.run(.copy([sandbox.url("사진")], to: disk)).failures.isEmpty)

        // 디스크 안에서.
        #expect(await sandbox.run(.duplicate([folder])).failures.isEmpty)
        #expect(await sandbox.run(.rename(folder, to: "그림")).failures.isEmpty)
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(await sandbox.run(.newFolder(in: disk, name: "새 폴더")).failures.isEmpty)
        // 이름이 이미 있으면 빈 폴더라도 덮어쓰지 않는다.
        let error = #expect(throws: NSError.self) {
            try FileSystemPrimitives.renameExclusive(folder, to: disk.appendingPathComponent("새 폴더", isDirectory: true))
        }
        #expect(error?.code == Int(EEXIST))

        // 디스크 → 내장. 속성을 담은 "._" 파일은 따라오지 않는다.
        let home = try sandbox.folder("home")
        #expect(await sandbox.run(.move([folder], to: home)).failures.isEmpty)
        #expect(sandbox.names(in: "home/사진") == ["a.txt", "빈 파일.txt", "하위"])
        #expect(sandbox.names(in: "home/사진/하위") == ["b.txt"])
        #expect(sandbox.read("home/사진/a.txt") == "에이")
        #expect(hasTag(sandbox.url("home/사진/a.txt")) && hasTag(sandbox.url("home/사진/하위")))
        #expect(!FileSystemPrimitives.exists(folder))
        let left = try FileManager.default.contentsOfDirectory(atPath: disk.path).filter { $0.contains(".dachsniff-") }
        #expect(left.isEmpty)
    }

    /// 사용자가 `._이름`으로 만든 보통 파일은 이 형식의 디스크에 본 항목과 함께 담을 수 없다. 말없이 잃지 않는다.
    @Test(.enabled(if: RealVolumeImage.enabled), arguments: ["ExFAT", "MS-DOS FAT32"])
    func keepsFilesNamedLikeAttributeFiles(fileSystem: String) async throws {
        let image = try RealVolumeImage(size: "64m", fileSystem: fileSystem)
        let sandbox = try FileOperationSandbox()
        let disk = URL(fileURLWithPath: image.mount, isDirectory: true)
        func read(_ path: String) -> String? { try? String(contentsOf: disk.appendingPathComponent(path), encoding: .utf8) }

        // 내장 → 디스크. 담지 못하는 파일을 알리고 원본을 남긴다.
        for index in 0..<6 {
            try setTag(sandbox.file("사진/\(index).txt", "본문"))
            try sandbox.file("사진/._\(index).txt", "메모 \(index)")
        }
        let result = await sandbox.run(.move([sandbox.url("사진")], to: disk))
        #expect(result.failures.map(\.kind) == [.attributeFilesLeftOut(6)])
        for index in 0..<6 {
            #expect(sandbox.read("사진/._\(index).txt") == "메모 \(index)")
            #expect(read("사진/\(index).txt") == "본문")
            #expect(hasTag(disk.appendingPathComponent("사진/\(index).txt")))
        }

        // 디스크 → 내장. 보통 파일은 그대로 옮기고, 속성이 든 파일은 본 항목만 옮긴다.
        // 보통 파일이거나 손상된 `._` 파일이 옆에 있으면 macOS는 본 항목의 속성을 읽지 못한다. 내용은 잃지 않아야 한다.
        // 속성을 읽지 못한 `._` 파일은 비어 있지 않으면 보통 파일로 함께 옮긴다.
        let mixed = disk.appendingPathComponent("섞임", isDirectory: true)
        try FileManager.default.createDirectory(at: mixed.appendingPathComponent("하위"), withIntermediateDirectories: true)
        let files = ["메모.txt", "빈.txt", "잘림.txt", "태그.txt", "하위/속.txt"]
        for name in files {
            let url = mixed.appendingPathComponent(name)
            try Data("본문 \(name)".utf8).write(to: url)
            try FileManager.default.setAttributes([.creationDate: created, .modificationDate: created], ofItemAtPath: url.path)
        }
        try setTag(mixed.appendingPathComponent("태그.txt"))
        let whole = try Data(contentsOf: mixed.appendingPathComponent("._태그.txt"))
        for (name, contents) in [("._메모.txt", Data("사용자 메모".utf8)), ("._빈.txt", Data()),
                                 ("._잘림.txt", whole.prefix(60)), ("._하위", whole.prefix(60))] {
            unlink(mixed.appendingPathComponent(name).path)
            try contents.write(to: mixed.appendingPathComponent(name))
        }
        let inner = mixed.appendingPathComponent("하위").path
        try FileManager.default.setAttributes([.creationDate: created, .modificationDate: created], ofItemAtPath: inner)
        let home = try sandbox.folder("home")
        let moved = await sandbox.run(.move([mixed], to: home))
        #expect(moved.failures == [])
        #expect(moved.progress.completedItems == moved.progress.totalItems)
        #expect(moved.progress.completedBytes == moved.progress.totalBytes)
        for name in files { #expect(sandbox.read("home/섞임/" + name) == "본문 \(name)") }
        for name in files + ["하위"] {
            let attributes = try FileManager.default.attributesOfItem(atPath: sandbox.url("home/섞임/" + name).path)
            for key in [FileAttributeKey.creationDate, .modificationDate] {
                #expect(abs(try #require(attributes[key] as? Date).timeIntervalSince(created)) < 3, "\(name) \(key.rawValue)")
            }
        }
        #expect(sandbox.read("home/섞임/._메모.txt") == "사용자 메모" && hasTag(sandbox.url("home/섞임/태그.txt")))
        for name in ["._잘림.txt", "._하위"] {
            #expect(try Data(contentsOf: sandbox.url("home/섞임/" + name)) == whole.prefix(60), "\(name)")
        }
        for name in ["._빈.txt", "._태그.txt"] { #expect(!sandbox.exists("home/섞임/" + name), "\(name)") }
        #expect(!FileSystemPrimitives.exists(mixed))

        // 파일 하나만 옮기면 원본을 지울 때 macOS가 옆의 파일도 지운다. 사본에 담기지 않는 내용이 있으면 옮기지 않는다.
        for (name, contents) in [("혼자.txt", Data("사용자 메모".utf8)), ("상함.txt", whole.dropLast()), ("빔.txt", Data())] {
            let url = disk.appendingPathComponent(name), file = AttributeFile.companion(of: url)
            try Data("본문".utf8).write(to: url)
            unlink(file.path)
            try contents.write(to: file)
            let kinds: [FileOperationError.Kind] = contents.isEmpty ? [] : [.wouldDeleteCompanion]
            #expect(await sandbox.run(.move([url], to: home)).failures.map(\.kind) == kinds, "\(name)")
            #expect(sandbox.exists("home/" + name) == contents.isEmpty && FileSystemPrimitives.exists(url) != contents.isEmpty)
            guard !contents.isEmpty else { continue }
            #expect(try Data(contentsOf: file) == contents)
            #expect(await sandbox.run(.copy([url], to: home)).failures == [])
            #expect(sandbox.read("home/" + name) == "본문")
            #expect(try Data(contentsOf: file) == contents)
        }

        // 둘을 함께 골라 옮겨도 태그가 본 항목을 따라간다.
        let names = ["._0.txt", "0.txt"].map { disk.appendingPathComponent("사진/" + $0) }
        #expect(FileSystemPrimitives.exists(names[0]))
        let both = await sandbox.run(.move(names, to: home))
        #expect(both.failures.isEmpty && both.completedMoveSources.count == 2)
        #expect(hasTag(sandbox.url("home/0.txt")) && !sandbox.exists("home/._0.txt"))
        #expect(names.allSatisfy { !FileSystemPrimitives.exists($0) })
    }
}
