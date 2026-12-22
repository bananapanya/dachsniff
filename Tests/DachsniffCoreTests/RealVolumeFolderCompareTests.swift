import Foundation
import Testing
@testable import DachsniffCore

/// 폴더 비교와 골라 보내기를 실제 볼륨 형식에서 확인한다. `DACHSNIFF_REALVOLUME=1`일 때만 돈다.
/// 날짜를 거칠게 적고(FAT32는 2초 단위) 속성을 `._` 파일에 두는 형식에서도, 복사한 파일은 같은 파일로 보여야 한다.
@Suite(.serialized, .enabled(if: RealVolumeImage.enabled)) struct RealVolumeFolderCompareTests {
    @Test(arguments: ["ExFAT", "MS-DOS FAT32", "HFS+", "Case-sensitive APFS"])
    func copiedFilesCompareAsTheSame(fileSystem: String) async throws {
        let image = try RealVolumeImage(size: "64m", fileSystem: fileSystem)
        let sandbox = try FileOperationSandbox()
        let disk = URL(fileURLWithPath: image.mount, isDirectory: true)
        let left = try sandbox.folder("원본")

        // 초가 홀수이고 소수점까지 있는 날짜, 자모로 나뉜 한글 이름, 태그가 붙은 파일.
        for (index, name) in ["a.txt", "한글 이름.txt".decomposedStringWithCanonicalMapping, "하위/b.txt", "하위/빈 파일"].enumerated() {
            let file = try sandbox.file("원본/\(name)", index == 3 ? "" : "내용 \(index)")
            let date = Date(timeIntervalSince1970: 1_750_000_001.75 + Double(index))
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        }
        try (sandbox.url("원본/a.txt") as NSURL).setResourceValue(["빨간색"], forKey: .tagNamesKey)
        try sandbox.file("원본/앱.app/Contents/Info.plist")
        // 예전에 디스크를 통째로 백업하면서 딸려 온 관리용 폴더. 디스크로 되돌려 보내지 않는다.
        try sandbox.file("원본/$RECYCLE.BIN/desktop.ini")

        func compare() throws -> FolderComparison {
            try #require(try FolderComparer(left: left, right: disk).run())
        }
        // 볼륨의 맨 위와 비교해도 `.fseventsd` 같은 관리용 폴더는 나오지 않는다.
        let first = try compare()
        #expect(Set(first.rows.map(\.path)) == ["a.txt", "한글 이름.txt", "앱.app", "하위"])
        #expect(first.rows.allSatisfy { $0.status == .only(.left) })
        #expect(await sandbox.run(.copyEach(first.copyPlan(to: .right, rows: first.rows).copies)).failures.isEmpty)
        #expect(try compare().lines == [])
        // 크기와 날짜가 같은 파일을 모두 읽어도 같다.
        var full = try #require(try FolderComparer(left: left, right: disk, checksContents: true).run())
        #expect(full.contentCheck?.totalCount == 4)
        full.checkContents()
        #expect(full.lines == [])
        #expect(full.contentCheck?.unreadCount == 0)

        // 원본을 고치면 그 파일만 나오고, 보내면 다시 같아진다.
        try sandbox.file("원본/하위/b.txt", "고친 내용입니다")
        try sandbox.file("원본/하위/c.txt")
        let second = try compare()
        #expect(second.lines == ["하위/b.txt 다름 · 왼쪽이 최신", "하위/c.txt 왼쪽에만 있음"])
        let result = await sandbox.run(.copyEach(second.copyPlan(to: .right, rows: second.rows).copies))
        #expect(result.failures.isEmpty)
        #expect(result.record.effects.count == 3)
        #expect(try compare().lines == [])

        // 실행 취소하면 예전 파일이 돌아온다.
        #expect(await sandbox.undo()?.failures.isEmpty == true)
        #expect(try compare().lines == second.lines)
        #expect(try String(contentsOf: disk.appendingPathComponent("하위/b.txt"), encoding: .utf8) == "내용 2")
        #expect(await sandbox.run(.copyEach(second.copyPlan(to: .right, rows: second.rows).copies)).failures.isEmpty)

        // 복사하자마자 고쳐서 크기는 같고 날짜도 1초밖에 다르지 않은 파일. 날짜를 2초 단위로 적는 FAT에서만 가릴 수 없다.
        let edited = disk.appendingPathComponent("a.txt")
        try Data("내용 9".utf8).write(to: edited)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_750_000_002.75)], ofItemAtPath: edited.path)
        var third = try compare()
        third.checkContents()
        #expect(third.lines == (fileSystem.contains("FAT32") ? [] : ["a.txt 내용이 다름"]))
        // 내용까지 비교하면 FAT에서도 가린다.
        var fourth = try #require(try FolderComparer(left: left, right: disk, checksContents: true).run())
        fourth.checkContents()
        #expect(fourth.lines == [fileSystem.contains("FAT32") ? "a.txt 내용만 다름" : "a.txt 내용이 다름"])
    }

    /// 비교 창을 열어 둔 채로도 디스크를 꺼낼 수 있어야 한다.
    @Test(arguments: ["ExFAT", "APFS"])
    func watchingDoesNotKeepTheDiskFromEjecting(fileSystem: String) async throws {
        let image = try RealVolumeImage(size: "64m", fileSystem: fileSystem)
        let sandbox = try FolderCompareSandbox()
        let queue = DispatchQueue(label: "test")
        var changes: [String] = []
        let watcher = try #require(FolderCompareWatcher(
            left: sandbox.left, right: URL(fileURLWithPath: image.mount, isDirectory: true), queue: queue
        ) { side, paths in changes += paths.map { "\(side) \($0)" } })
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "printf 1 > \"$1/a\"", "sh", image.mount]
        try process.run()
        process.waitUntilExit()
        for _ in 0..<500 where queue.sync(execute: { changes.isEmpty }) { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(queue.sync { changes.contains("right a") })
        let detached = try image.detach()
        #expect(detached.status == 0, "\(detached.output)")
        withExtendedLifetime(watcher) {}
    }
}
