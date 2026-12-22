import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// 하루 한 번의 기록과 용량 변화 창이 색인을 잠깐 쓰고 내리는 것(`SearchIndexService.beginTemporaryUse`).
extension BrowsingUITests {
    @Test func aTemporaryUseLoadsTheIndexAndThenLetsItGo() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = SearchIndexService(roots: [folder.path])
        defer { service.stop() }
        weak var engine: QuickSearchEngine?
        weak var index: FileIndex?
        engine = service.engine

        let first = service.beginTemporaryUse()
        let second = service.beginTemporaryUse()
        await wait(10) { service.status.state == .ready }
        #expect(service.isRunning && !service.isStarted)
        index = service.engine.index
        #expect(index?.count == 1)
        // 곧 사라질 색인의 크기를 탐색 화면에 주지 않는다. 표는 준비된 뒤 작업 큐에서 생긴다.
        await pause(0.2)
        #expect(service.folderSizes.table == nil)

        first.cancel()
        #expect(service.isRunning && service.engine === engine)
        second.cancel()
        second.cancel()
        #expect(!service.isRunning)
        await wait(10) { engine == nil && index == nil }
        #expect(engine == nil && index == nil)
        #expect(service.status.state == .idle)

        let again = service.beginTemporaryUse()
        await wait(10) { service.status.state == .ready }
        #expect(service.engine.index.count == 1)
        again.cancel()
    }

    /// 다음 쓰기는 놓을 때 저장한 색인에서 이어 간다. 하루 한 번의 기록이 날마다 디스크 전체를 다시 읽으면 안 된다.
    @Test func theNextTemporaryUseContinuesFromTheSavedIndex() async throws {
        let folder = try temporaryFolder(["a.txt"]), saved = folder.appendingPathExtension("snapshot")
        defer { [folder, saved].forEach { try? FileManager.default.removeItem(at: $0) } }
        let service = SearchIndexService(roots: [folder.path], snapshotURL: saved)
        defer { service.stop() }
        func create(_ name: String) throws { try Data().write(to: folder.appendingPathComponent(name)) }

        let first = service.beginTemporaryUse()
        await wait(10) { service.status.state == .ready }
        #expect(!service.status.loadedFromSnapshot)
        try create("while-on.txt")
        await wait(10) { service.engine.index.count == 2 }
        first.cancel()
        await wait(10) { service.status.state == .idle }

        try create("while-off.txt")
        let second = service.beginTemporaryUse()
        await wait(10) { service.status.state == .ready && service.engine.index.count == 3 }
        #expect(service.status.loadedFromSnapshot && service.engine.index.count == 3)
        second.cancel()
    }

    /// 놓는 동안(스냅샷을 저장하는 동안) 다시 쓰면 새 엔진이 이어서 켜진다.
    @Test func aTemporaryUseDuringTheReleaseStartsAgain() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = SearchIndexService(roots: [folder.path])
        defer { service.stop() }
        let first = service.beginTemporaryUse()
        await wait(10) { service.status.state == .ready }
        let engine = service.engine
        first.cancel()
        let second = service.beginTemporaryUse()
        await wait(10) { service.engine !== engine && service.status.state == .ready }
        #expect(service.engine !== engine && service.status.state == .ready)
        second.cancel()
    }

    @Test func quickSearchTakesOverATemporaryIndex() async throws {
        let folder = try temporaryFolder(["a.txt"]), volume = try temporaryFolder(["movie.mov"])
        defer { [folder, volume].forEach { try? FileManager.default.removeItem(at: $0) } }
        let service = SearchIndexService(roots: [folder.path], volumes: FixedVolumes(volume))
        defer { service.stop() }
        let use = service.beginTemporaryUse()
        await wait(10) { service.status.state == .ready }
        let engine = service.engine
        // 잠깐 쓰는 동안에는 외장 볼륨을 훑지 않는다.
        await pause(0.2)
        #expect(service.status.volumeRoots.isEmpty)

        service.start()
        use.cancel()
        await wait(10) { service.folderSizes.table != nil && !service.status.volumeRoots.isEmpty }
        #expect(service.isStarted && service.engine === engine)
        #expect(service.status.state == .ready)
        #expect(service.folderSizes.table != nil)
        #expect(service.status.volumeRoots == [SearchIndexService.canonicalPath(volume)])
    }

    @Test func excludingAFolderDuringATemporaryUseKeepsTheUse() async throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let skipped = folder.appendingPathComponent("skipped", isDirectory: true)
        try FileManager.default.createDirectory(at: skipped, withIntermediateDirectories: false)
        let service = SearchIndexService(roots: [folder.path])
        defer { service.stop() }
        let use = service.beginTemporaryUse()
        await wait(10) { service.status.state == .ready }
        let engine = service.engine
        service.addExcludedFolders([skipped]) {}
        defer { service.excludedFolders.forEach(service.removeExcludedFolder) }
        await wait(10) { service.engine !== engine && service.status.state == .ready }
        #expect(service.engine.index.count == 1)
        #expect(service.engine.configuration.coverage != engine.configuration.coverage)
        use.cancel()
        #expect(!service.isRunning)
    }
}

/// 폴더 하나를 연결된 외장 볼륨처럼 보인다.
private final class FixedVolumes: VolumeListSource {
    let volumes: [VolumeInfo]

    init(_ folder: URL) {
        volumes = [VolumeInfo(url: folder, name: "USB", isEjectable: true, isInternal: false)]
    }

    func observe(_ handler: @escaping ([VolumeInfo]) -> Void) -> Observation {
        Observation {}
    }
}
