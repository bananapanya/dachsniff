import Foundation
import Testing
@testable import DachsniffCore

/// 사본이 원본과 같은지, 폴더 안의 특이한 항목 때문에 폴더 전체를 잃지 않는지.
@Suite struct FileCopyFidelityTests {
    private func options(cloning: Bool) -> FileOperationOptions {
        var options = FileOperationOptions()
        options.tuning.allowsCloning = cloning
        return options
    }

    private func dates(_ url: URL) throws -> [Date?] {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return [attributes[.creationDate] as? Date, attributes[.modificationDate] as? Date]
    }

    @Test(arguments: [true, false])
    func keepsCreationAndModificationDates(cloning: Bool) async throws {
        let sandbox = try FileOperationSandbox()
        try sandbox.file("src/폴더/하위/a.txt")
        let locked = try sandbox.file("src/폴더/잠김.txt")
        let dest = try sandbox.folder("dest")
        let paths = ["폴더/하위/a.txt", "폴더/잠김.txt", "폴더/하위", "폴더"]
        for (index, path) in paths.enumerated() {
            let created = Date(timeIntervalSince1970: 1_262_304_000 + Double(index))
            try FileManager.default.setAttributes(
                [.creationDate: created, .modificationDate: created.addingTimeInterval(86_400)],
                ofItemAtPath: sandbox.url("src/" + path).path)
        }
        try sandbox.lock("src/폴더/잠김.txt")

        let result = await sandbox.run(.copy([sandbox.url("src/폴더")], to: dest), options: options(cloning: cloning))

        #expect(result.failures.isEmpty)
        for path in paths {
            #expect(try dates(sandbox.url("dest/" + path)) == dates(sandbox.url("src/" + path)), "\(path)")
        }
        #expect(FileSystemPrimitives.lstatInfo(sandbox.url("dest/폴더/잠김.txt"))?.st_flags
                == FileSystemPrimitives.lstatInfo(locked)?.st_flags)
    }

    @Test(arguments: [true, false])
    func copiesFoldersThatContainSocketsAndPipes(cloning: Bool) async throws {
        let sandbox = try FileOperationSandbox()
        try sandbox.file("src/a.txt")
        try sandbox.file("src/z.txt")
        #expect(mkfifo(sandbox.url("src/pipe").path, 0o644) == 0)
        try makeSocket(at: sandbox.url("src/agent.sock"))
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([sandbox.url("src")], to: dest), options: options(cloning: cloning))

        #expect(result.failures.isEmpty)
        // 소켓은 만든 프로그램 없이는 쓸 수 없어 옮기지 않는다(`cp -R`과 같다).
        #expect(sandbox.names(in: "dest/src") == ["a.txt", "pipe", "z.txt"])
        #expect(FileSystemPrimitives.lstatInfo(sandbox.url("dest/src/pipe")).map { $0.st_mode & S_IFMT } == S_IFIFO)
        #expect(result.progress.completedItems == result.progress.totalItems)
    }

    /// 유닉스 소켓의 경로는 104바이트까지라 짧은 경로에 만든 뒤 옮긴다.
    private func makeSocket(at url: URL) throws {
        let short = "/tmp/dachsniff-\(UUID().uuidString.prefix(8))"
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(short.utf8)) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        try #require(bound == 0)
        try FileManager.default.moveItem(atPath: short, toPath: url.path)
    }

    @Test func namesTheItemInsideTheFolderThatFailed() async throws {
        let sandbox = try FileOperationSandbox()
        try sandbox.file("src/a.txt")
        let secret = try sandbox.file("src/하위/비밀.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: secret.path)
        let dest = try sandbox.folder("dest")

        let result = await sandbox.run(.copy([sandbox.url("src")], to: dest))

        #expect(result.failures.map(\.kind) == [.permissionDenied])
        #expect(result.failures.first?.url.lastPathComponent == "비밀.txt")
        #expect(sandbox.names(in: "dest").isEmpty)
    }

    @Test func refusesFilesLargerThanTheVolumeAcceptsBeforeCopying() async throws {
        let sandbox = try FileOperationSandbox()
        try sandbox.file("src/영상/작은.mov", "123")
        try sandbox.file("src/영상/하위/큰.mov", "123456")
        let small = try sandbox.file("src/메모.txt", "1234")
        let dest = try sandbox.folder("dest")
        var options = FileOperationOptions()
        options.tuning.maximumFileSize = 5
        options.tuning.onDataChunk = { Issue.record("넘는 파일을 찾기 전에 쓰면 안 된다") }

        let result = await sandbox.run(.copy([sandbox.url("src/영상"), small], to: dest), options: options)

        #expect(result.failures.map(\.kind) == [.fileTooLarge])
        #expect(result.failures.first?.url.lastPathComponent == "큰.mov")
        #expect(result.failures.first?.message.contains("4GB") == true)
        // 나머지 항목은 복사한다.
        #expect(sandbox.names(in: "dest") == ["메모.txt"])
    }
}
