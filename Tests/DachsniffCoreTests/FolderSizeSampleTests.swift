import Testing
import Foundation
@testable import DachsniffCore

/// 파일(전체 경로 → MB)만 든 색인에서 모은 기록.
func sizeSample(
    _ megabytes: [String: Int64], date: Date = Date(timeIntervalSince1970: 1_800_000_000), coverage: String = "c1",
    unreadable: [String] = [], availableBytes: Int64? = nil
) -> FolderSizeSample {
    let index = FileIndex()
    var folders = ["/": index.addRoot(path: "/")]
    for (path, size) in megabytes {
        var parent = "/"
        let names = path.split(separator: "/").map(String.init)
        for name in names.dropLast() {
            let child = parent == "/" ? "/" + name : parent + "/" + name
            if folders[child] == nil { folders[child] = index.insert(name: name, under: folders[parent]!, isDirectory: true)! }
            parent = child
        }
        index.insert(name: names.last!, under: folders[parent]!, isDirectory: false, size: size * 1_000_000)
    }
    return FolderSizeSample(
        date: date, coverage: coverage, unreadable: unreadable, availableBytes: availableBytes,
        folders: FolderSizeSample.folders(in: index, roots: ["/"]))
}

@Suite struct FolderSizeSampleTests {
    private func sizes(_ sample: FolderSizeSample) -> [String: Int64] {
        Dictionary(uniqueKeysWithValues: zip(sample.paths, sample.sizes.map { $0 / 1_000_000 }))
    }

    @Test func keepsLargeFoldersWithTheirWholeSize() {
        let sample = sizeSample(["/a/b/x": 30, "/a/y": 5, "/작은/z": 0, "/사진/2026/p": 7])
        #expect(sizes(sample) == ["/": 42, "/a": 35, "/a/b": 30, "/사진": 7, "/사진/2026": 7])
        #expect(sample.paths == sample.paths.sorted())
    }

    @Test func stopsAtTheDepthLimitButCountsWhatIsBelow() {
        let sample = sizeSample(["/1/2/3/4/5/6/7/8/9/10/x": 3])
        #expect(sample.paths.last == "/1/2/3/4/5/6/7/8")
        #expect(sample.sizes.allSatisfy { $0 == 3_000_000 })
    }

    @Test func usesTheAllocatedSizeAndLeavesVolumeRootsOut() throws {
        let index = FileIndex()
        let root = index.addRoot(path: "/")
        let volume = index.addRoot(path: "/Volumes/USB")
        let folder = try #require(index.insert(name: "docker", under: root, isDirectory: true))
        index.insert(name: "sparse.raw", under: folder, isDirectory: false, size: 900_000_000_000, allocatedSize: 2_000_000)
        let movies = try #require(index.insert(name: "Movies", under: volume, isDirectory: true))
        index.insert(name: "m", under: movies, isDirectory: false, size: 50_000_000)

        let folders = FolderSizeSample.folders(in: index, roots: ["/"])
        #expect(Dictionary(uniqueKeysWithValues: folders.map { ($0.path, $0.size) }) == ["/": 2_000_000, "/docker": 2_000_000])
    }

    /// 칸을 다시 쓰고 항목을 옮기면 부모가 자식보다 뒤 번호가 된다.
    @Test func followsMovedFolders() throws {
        let index = FileIndex()
        let root = index.addRoot(path: "/")
        let a = try #require(index.insert(name: "a", under: root, isDirectory: true))
        let b = try #require(index.insert(name: "b", under: a, isDirectory: true))
        index.insert(name: "x", under: b, isDirectory: false, size: 4_000_000)
        let late = try #require(index.insert(name: "late", under: root, isDirectory: true))
        index.move(a, to: late)
        #expect(FolderSizeSample.folders(in: index, roots: ["/"]).map(\.path).sorted() == ["/", "/late", "/late/a", "/late/a/b"])
    }

    /// 거의 빈 디스크에서도 "아직 모으지 못했다"와 구별되어야 한다.
    @Test func recordsTheRootEvenWhenItIsSmall() {
        let index = FileIndex()
        index.addRoot(path: "/r")
        #expect(FolderSizeSample.folders(in: index, roots: ["/r"]).map(\.path) == ["/r"])
    }

    @Test func survivesCompression() throws {
        let sample = sizeSample(["/사진/a": 30, "/b/c/x": 5], unreadable: ["/private/x"], availableBytes: 123)
        #expect(try FolderSizeSample(compressed: sample.compressed()) == sample)
        #expect(throws: (any Error).self) { try FolderSizeSample(compressed: Data("깨진 파일".utf8)) }
    }

    @Test func rejectsPathsWithoutSizesAndUnknownVersions() throws {
        func decode(version: Int, sizes: String) throws -> FolderSizeSample {
            let json = #"{"version":\#(version),"date":0,"coverage":"c","unreadable":[],"paths":["/","/a"],"sizes":\#(sizes)}"#
            return try JSONDecoder().decode(FolderSizeSample.self, from: Data(json.utf8))
        }
        #expect(try decode(version: 1, sizes: "[3,2]").sizes == [3, 2])
        #expect(throws: (any Error).self) { try decode(version: 1, sizes: "[3]") }
        #expect(throws: (any Error).self) { try decode(version: 2, sizes: "[3,2]") }
    }

    // MARK: - 엔진

    @Test func coverageFollowsWhatIsIndexed() {
        let base = QuickSearchEngine.Configuration(roots: ["/"])
        var excluded = base
        excluded.exclusions.paths.insert("/Users/me/Big")
        var moved = base
        moved.snapshotURL = URL(fileURLWithPath: "/tmp/x")
        #expect(base.coverage == QuickSearchEngine.Configuration(roots: ["/"]).coverage)
        #expect(base.coverage == moved.coverage)
        #expect(base.coverage != excluded.coverage)
        #expect(base.coverage != QuickSearchEngine.Configuration(roots: ["/Users"]).coverage)
        #expect(base.coverage.allSatisfy { $0.isHexDigit })
    }

    @Test func engineGivesASampleOnlyWhenReady() async throws {
        let tree = try TemporaryTree("history")
        try tree.makeFile("큰 폴더/a", bytes: 3_000_000)
        try tree.makeFile("작은 폴더/b", bytes: 10)
        let engine = QuickSearchEngine(configuration: .init(roots: [tree.path], eventLatency: 0.1))
        defer { engine.stop(saveSnapshot: false) }
        #expect(engine.folderSizeSample() == nil)
        engine.start()
        #expect(await eventually { engine.status.state == .ready })

        let sample = try #require(engine.folderSizeSample())
        #expect(abs(sample.date.timeIntervalSinceNow) < 60)
        #expect(sample.coverage == engine.configuration.coverage)
        #expect(sample.paths == [tree.path, tree.fullPath("큰 폴더")])
        #expect(sample.sizes.allSatisfy { $0 >= 3_000_000 })
        #expect(sample.unreadable.isEmpty)
        #expect((sample.availableBytes ?? 0) > 0)
    }

    /// 잠깐씩만 켜는 엔진은 정기 점검까지 가지 못한다. 기록할 때 오래된 색인을 다시 훑어야 어긋난 것이 쌓이지 않는다.
    @Test func engineScansAgainWhenTheLastFullScanIsOld() async throws {
        let tree = try TemporaryTree("history")
        try tree.makeFile("a/x", bytes: 3_000_000)
        let engine = QuickSearchEngine(configuration: .init(roots: [tree.path], eventLatency: 0.1))
        defer { engine.stop(saveSnapshot: false) }
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        let old = Date(timeIntervalSinceNow: -15 * 24 * 3600)
        engine.workQueue.sync { engine.lastFullScan = old }
        #expect(engine.folderSizeSample() == nil)
        #expect(await eventually { engine.folderSizeSample() != nil })
        #expect(engine.workQueue.sync { engine.lastFullScan ?? old } > Date(timeIntervalSinceNow: -60))

        // 놓친 변경이 있으면 방금 훑은 것이 아닌 한 다시 훑는다.
        let missed = DispatchWorkItem {}
        engine.workQueue.sync { engine.pendingFullScan = missed }
        #expect(engine.folderSizeSample() != nil)
        engine.workQueue.sync { engine.lastFullScan = Date(timeIntervalSinceNow: -3600) }
        #expect(engine.folderSizeSample() == nil)
        #expect(await eventually { engine.folderSizeSample() != nil })
        #expect(missed.isCancelled)
    }

    @Test func engineRecordsFoldersItCouldNotRead() async throws {
        let tree = try TemporaryTree("history")
        try tree.makeFile("잠김/a", bytes: 10)
        try tree.makeFile("대기/b", bytes: 10)
        let gate = DispatchSemaphore(value: 0)
        let waiting = tree.fullPath("대기"), locked = tree.fullPath("잠김")
        let engine = QuickSearchEngine(configuration: .init(roots: [tree.path], eventLatency: 0.1))
        engine.directoryLister = { path in
            // 동의를 기다리는 폴더처럼 멈춘다.
            if path == waiting { gate.wait() }
            return path == locked ? .failure(.permissionDenied) : DirectoryScanner.list(path)
        }
        defer {
            gate.signal()
            engine.stop(saveSnapshot: false)
        }
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        let sample = try #require(engine.folderSizeSample())
        #expect(sample.unreadable == [waiting, locked].sorted())
    }
}

@Suite struct FreedMemoryTests {
    private func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    @Test func returnsTheMemoryOfLargeArrays() throws {
        var arrays = (1...8).map { [UInt8](repeating: UInt8($0), count: 50_000_000) }
        let full = footprint()
        try #require(full > 400_000_000)
        arrays.removeAll()
        FreedMemory.returnToSystem()
        #expect(footprint() < full - 300_000_000)
    }
}
