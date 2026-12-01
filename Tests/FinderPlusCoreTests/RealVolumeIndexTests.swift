import Foundation
import Testing
@testable import FinderPlusCore

/// 실제 볼륨(디스크 이미지)을 볼륨 루트로 색인해 보는 수동 점검. `FINDERPLUS_REALVOLUME=1`일 때만 돈다.
///
/// 임시 폴더에 작은 APFS 디스크 이미지를 만들어 `hdiutil attach -nobrowse`로 붙이고(Finder에 보이지 않는다), 그 안에서만
/// 파일을 만든다. 확인하는 것: 볼륨의 파일이 검색되는지, FSEvents로 만들기·이름 바꾸기·지우기를 따라가는지,
/// `releaseVolumeRoot` 뒤 `hdiutil detach`(강제 없이)가 성공하는지, 그때 DiskArbitration 해제 승인 콜백
/// (`VolumeUnmountWatcher`)이 권한 없이 불리는지. 훑는 중에 놓고 꺼내는 경우도 본다.
/// 끝나면(실패해도) 강제로 떼고 이미지를 지운다. 숫자와 경과는 표준 출력에 `[realvolume]`로 찍는다.
///
/// ```bash
/// FINDERPLUS_REALVOLUME=1 swift test --filter RealVolumeIndexTests
/// ```
@Suite(.serialized) struct RealVolumeIndexTests {
    private static let enabled = ProcessInfo.processInfo.environment["FINDERPLUS_REALVOLUME"] == "1"

    private func log(_ line: String) {
        print("[realvolume] " + line)
    }

    // MARK: - 디스크 이미지

    private struct Image {
        let directory: URL
        let mount: String
    }

    @discardableResult
    private func hdiutil(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        log("hdiutil \(arguments.joined(separator: " ")) → \(process.terminationStatus)")
        return (process.terminationStatus, output)
    }

    /// 디스크 이미지를 만들어 붙이고 마운트 위치를 돌려준다.
    private func attachImage(size: String) throws -> Image {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-realvolume-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "FPVolTest\(UUID().uuidString.prefix(6))"
        let imagePath = directory.appendingPathComponent("volume.dmg").path
        let created = try hdiutil(["create", "-size", size, "-fs", "APFS", "-volname", name, imagePath])
        guard created.status == 0 else {
            try? FileManager.default.removeItem(at: directory)
            throw ImageError.failed("create: \(created.output)")
        }
        let attached = try hdiutil(["attach", "-nobrowse", "-plist", imagePath])
        guard attached.status == 0,
              let plist = try PropertyListSerialization.propertyList(from: Data(attached.output.utf8), format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mount = entities.compactMap({ $0["mount-point"] as? String }).first else {
            try? FileManager.default.removeItem(at: directory)
            throw ImageError.failed("attach: \(attached.output)")
        }
        log("mounted \(mount)")
        return Image(directory: directory, mount: mount)
    }

    /// 정리: 아직 붙어 있으면 강제로 떼고 이미지를 지운다.
    private func cleanUp(_ image: Image) {
        if FileManager.default.fileExists(atPath: image.mount) {
            _ = try? hdiutil(["detach", "-force", image.mount])
        }
        try? FileManager.default.removeItem(at: image.directory)
    }

    private enum ImageError: Error {
        case failed(String)
    }

    // MARK: - 엔진

    private func makeEngine(base: String) -> QuickSearchEngine {
        QuickSearchEngine(configuration: .init(
            roots: [base], exclusions: .default, snapshotURL: nil, eventLatency: 0.2, autosaveInterval: nil
        ))
    }

    private func count(_ engine: QuickSearchEngine, _ text: String) -> Int {
        (try? engine.search(SearchQuery(text: text)))?.totalCount ?? -1
    }

    private func makeFile(_ path: String) throws {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
    }

    /// 해제 승인 콜백을 등록해 불린 마운트 위치를 모은다. 불리면 엔진이 그 볼륨을 놓게 한다(앱과 같다).
    private func makeWatcher(_ engine: QuickSearchEngine, approvals: Approvals) -> VolumeUnmountWatcher {
        VolumeUnmountWatcher { path in
            let released = engine.releaseVolumeRoot(path, timeout: 1)
            approvals.append("\(path) released=\(released)")
        }
    }

    private final class Approvals: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []
        func append(_ item: String) { lock.withLock { items.append(item) } }
        var all: [String] { lock.withLock { items } }
    }

    // MARK: - 점검

    @Test(.enabled(if: enabled))
    func indexesFollowsChangesAndDetachesWithoutForce() async throws {
        let base = try TemporaryTree("realvolume-base")
        try base.makeFile("base-only.txt")
        let image = try attachImage(size: "64m")
        defer { cleanUp(image) }
        let mount = image.mount
        try makeFile(mount + "/docs/fpvol-alpha.txt")
        try makeFile(mount + "/fpvol-beta.txt")

        let engine = makeEngine(base: base.path)
        defer { engine.stop(saveSnapshot: false) }
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([mount])
        let indexed = await eventually {
            engine.status.volumeRoots == [mount] && engine.status.scanningVolumes.isEmpty
                && self.count(engine, "fpvol-alpha") == 1
        }
        #expect(indexed)
        #expect(count(engine, "fpvol-beta") == 1)
        log("indexed: roots=\(engine.status.volumeRoots) entries=\(engine.status.entryCount)")

        // FSEvents로 볼륨 안의 변경을 따라간다.
        try makeFile(mount + "/docs/fpvol-new.txt")
        #expect(await eventually { self.count(engine, "fpvol-new") == 1 })
        try FileManager.default.moveItem(atPath: mount + "/docs/fpvol-new.txt", toPath: mount + "/fpvol-renamed.txt")
        #expect(await eventually { self.count(engine, "fpvol-new") == 0 && self.count(engine, "fpvol-renamed") == 1 })
        try FileManager.default.removeItem(atPath: mount + "/fpvol-renamed.txt")
        #expect(await eventually { self.count(engine, "fpvol-renamed") == 0 })

        let approvals = Approvals()
        let watcher = makeWatcher(engine, approvals: approvals)
        #expect(watcher.start())
        defer { watcher.stop() }

        let started = Date()
        #expect(engine.releaseVolumeRoot(mount, timeout: 5))
        log(String(format: "release: %.0f ms", Date().timeIntervalSince(started) * 1000))
        #expect(count(engine, "fpvol-alpha") == 0)
        #expect(engine.status.volumeRoots.isEmpty)

        let detached = try hdiutil(["detach", mount])
        #expect(detached.status == 0, "강제 없이 떼지 못함: \(detached.output)")
        // DiskArbitration 해제 승인이 권한 없이 불렸는지(다른 곳의 꺼내기를 앱이 알 수 있는지).
        log("approvals: \(approvals.all)")
        #expect(approvals.all.contains { $0.hasPrefix(mount + " ") })
        #expect(count(engine, "base-only") == 1)
    }

    @Test(.enabled(if: enabled))
    func detachesAfterReleasingDuringAScan() async throws {
        let base = try TemporaryTree("realvolume-base")
        try base.makeFile("base-only.txt")
        let image = try attachImage(size: "256m")
        defer { cleanUp(image) }
        let mount = image.mount
        for group in 0..<200 {
            for item in 0..<50 {
                try makeFile(String(format: "%@/group-%03d/fpvol-item-%03d-%02d.dat", mount, group, group, item))
            }
        }
        log("made 10,000 files")

        let engine = makeEngine(base: base.path)
        defer { engine.stop(saveSnapshot: false) }
        // 훑기가 너무 빨리 끝나지 않게 볼륨의 폴더 읽기를 조금씩 늦춘다(200개 폴더 × 10 ms).
        engine.directoryLister = { path in
            if path.hasPrefix(mount) { usleep(10_000) }
            return DirectoryScanner.list(path)
        }
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        let approvals = Approvals()
        let watcher = makeWatcher(engine, approvals: approvals)
        #expect(watcher.start())
        defer { watcher.stop() }

        engine.setVolumeRoots([mount])
        let scanning = await eventually { (engine.status.scanningVolumes[mount]?.entries ?? 0) > 0 }
        #expect(scanning)
        log("scanning: \(engine.status.scanningVolumes[mount]?.entries ?? 0) entries so far")

        let started = Date()
        #expect(engine.releaseVolumeRoot(mount, timeout: 5))
        log(String(format: "release during scan: %.0f ms", Date().timeIntervalSince(started) * 1000))
        #expect(engine.status.scanningVolumes.isEmpty)
        #expect(count(engine, "fpvol-item") == 0)

        let detached = try hdiutil(["detach", mount])
        #expect(detached.status == 0, "강제 없이 떼지 못함: \(detached.output)")
        log("approvals: \(approvals.all)")
        #expect(count(engine, "base-only") == 1)
    }
}
