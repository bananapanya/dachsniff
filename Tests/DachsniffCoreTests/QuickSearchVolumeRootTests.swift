import Testing
import Foundation
@testable import DachsniffCore

/// 볼륨 루트(외장·네트워크 볼륨 자리): 기본 루트 밖의 임시 폴더를 볼륨 루트로 붙였다 뗀다.
@Suite final class QuickSearchVolumeRootTests {
    private let tree: TemporaryTree
    private let snapshot: URL
    private let base: String
    private let volume: String

    init() throws {
        tree = try TemporaryTree("volume-root")
        snapshot = tree.url("state/index.fpix")
        base = tree.fullPath("base")
        volume = tree.fullPath("usb")
        try tree.makeFile("base/docs/base-plan.txt")
        try tree.makeFile("usb/photos/usb-trip.jpg")
        try tree.makeFile("usb/usb-readme.txt")
    }

    /// 기본 제외 규칙을 쓴다. 임시 폴더는 제외 경로(`/private/var/folders`) 안이지만 루트 자신은 색인돼야 한다.
    private func makeEngine(lister: BlockingLister? = nil) -> QuickSearchEngine {
        let engine = QuickSearchEngine(configuration: .init(
            roots: [base], exclusions: .default, snapshotURL: snapshot, eventLatency: 0.05, autosaveInterval: nil
        ))
        if let lister { engine.directoryLister = lister.list }
        return engine
    }

    private func names(_ engine: QuickSearchEngine, _ text: String) -> Set<String> {
        Set(((try? engine.search(SearchQuery(text: text)))?.hits ?? []).map(\.name))
    }

    private func volumeReady(_ engine: QuickSearchEngine) async -> Bool {
        await eventually {
            engine.status.volumeRoots == [self.volume] && engine.status.scanningVolumes.isEmpty
                && self.names(engine, "usb-trip") == ["usb-trip.jpg"]
        }
    }

    @Test func aVolumeRootIsSearchableAndRemovableWithoutRebuildingTheBase() async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        let states = StateRecorder()
        let observation = engine.observeStatus(on: DispatchQueue(label: "test.status")) { states.record($0.state) }
        let baseCount = engine.status.entryCount

        engine.setVolumeRoots([volume + "/"])
        #expect(await volumeReady(engine))
        #expect(names(engine, "usb-readme") == ["usb-readme.txt"])
        #expect(names(engine, "base-plan") == ["base-plan.txt"])
        #expect(engine.status.entryCount == baseCount + 3)
        #expect(engine.index.rootPaths == [base, volume])
        // 기본 루트로 범위를 좁히면 볼륨 항목은 빠진다(따로 선 나무다).
        let scoped = try engine.search(SearchQuery(text: "usb", underPath: base))
        #expect(scoped.hits.isEmpty)

        // 같은 목록을 다시 줘도 다시 훑지 않는다.
        engine.setVolumeRoots([volume])
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(engine.status.scanningVolumes.isEmpty)

        engine.setVolumeRoots([])
        #expect(await eventually { self.names(engine, "usb").isEmpty && engine.status.volumeRoots.isEmpty })
        #expect(engine.index.rootPaths == [base])
        #expect(engine.status.entryCount == baseCount)
        #expect(engine.status.state == .ready)
        #expect(!states.sawBuilding)
        observation.cancel()
        engine.stop(saveSnapshot: false)
    }

    @Test func changesUnderAVolumeRootFollowFileEvents() async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(await volumeReady(engine))

        try tree.makeFile("usb/new-folder/usb-created.txt")
        #expect(await eventually { self.names(engine, "usb-created") == ["usb-created.txt"] })
        try tree.move("usb/usb-readme.txt", "usb/photos/usb-renamed.txt")
        #expect(await eventually {
            self.names(engine, "usb-renamed") == ["usb-renamed.txt"] && self.names(engine, "usb-readme").isEmpty
        })
        let renamed = try engine.search(SearchQuery(text: "usb-renamed")).hits.first
        #expect(renamed?.path == tree.fullPath("usb/photos/usb-renamed.txt"))
        try tree.remove("usb/photos/usb-trip.jpg")
        #expect(await eventually { self.names(engine, "usb-trip").isEmpty })
        // 기본 루트도 그대로 따라간다.
        try tree.makeFile("base/base-later.txt")
        #expect(await eventually { self.names(engine, "base-later") == ["base-later.txt"] })
        engine.stop(saveSnapshot: false)
    }

    @Test func aVanishedVolumeRootIsDroppedWithoutRebuildingTheBase() async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(await volumeReady(engine))
        let states = StateRecorder()
        let observation = engine.observeStatus(on: DispatchQueue(label: "test.status")) { states.record($0.state) }

        try FileManager.default.removeItem(atPath: volume)
        #expect(await eventually { engine.status.volumeRoots.isEmpty && engine.index.rootPaths == [self.base] })
        #expect(names(engine, "usb").isEmpty)
        #expect(names(engine, "base-plan") == ["base-plan.txt"])
        #expect(engine.status.state == .ready)
        #expect(!states.sawBuilding)

        // 다시 생기면(다시 연결) 다시 붙일 수 있다.
        try tree.makeFile("usb/usb-again.txt")
        engine.setVolumeRoots([volume])
        #expect(await eventually { self.names(engine, "usb-again") == ["usb-again.txt"] })
        observation.cancel()
        engine.stop(saveSnapshot: false)
    }

    @Test func volumeRootsAreNotRestoredFromTheSnapshot() async throws {
        let first = makeEngine()
        first.start()
        #expect(await eventually { first.status.state == .ready })
        first.setVolumeRoots([volume])
        #expect(await volumeReady(first))
        first.stop()

        // 지문과 루트는 기본 루트만이다.
        let (_, info) = try IndexSnapshot.load(from: snapshot)
        #expect(info.roots == [base])
        #expect(info.configurationTag == first.configuration.tag)
        #expect(!info.configurationTag.contains("usb"))

        let second = makeEngine()
        second.start()
        #expect(await eventually { second.status.state == .ready })
        #expect(second.status.loadedFromSnapshot)
        #expect(second.status.snapshotRejection == nil)
        #expect(second.index.rootPaths == [base])
        #expect(names(second, "usb").isEmpty)
        #expect(second.status.volumeRoots.isEmpty)
        #expect(names(second, "base-plan") == ["base-plan.txt"])

        second.setVolumeRoots([volume])
        #expect(await volumeReady(second))
        #expect(second.status.loadedFromSnapshot)
        second.stop(saveSnapshot: false)
    }

    @Test func volumeRootsRequestedBeforeStartAreAppliedOnceTheIndexIsReady() async throws {
        let engine = makeEngine()
        engine.setVolumeRoots([volume])
        engine.start()
        #expect(await volumeReady(engine))
        #expect(names(engine, "base-plan") == ["base-plan.txt"])
        #expect(engine.index.rootPaths == [base, volume])
        engine.stop(saveSnapshot: false)

        // 멈춘 뒤에는 무시한다.
        engine.setVolumeRoots([])
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(engine.index.rootPaths == [base, volume])
    }

    @Test func rebuildingTheBaseKeepsTheVolumeRoots() async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(await volumeReady(engine))
        let states = StateRecorder()
        let observation = engine.observeStatus(on: DispatchQueue(label: "test.status")) { states.record($0.state) }

        engine.workQueue.async(execute: DispatchWorkItem { engine.rebuild() })
        #expect(await eventually { states.sawBuilding && engine.status.state == .ready })
        #expect(await volumeReady(engine))
        #expect(engine.index.rootPaths == [base, volume])
        #expect(names(engine, "base-plan") == ["base-plan.txt"])
        // 다시 만든 스트림이 볼륨 루트도 감시한다.
        try tree.makeFile("usb/usb-after-rebuild.txt")
        #expect(await eventually { self.names(engine, "usb-after-rebuild") == ["usb-after-rebuild.txt"] })
        observation.cancel()
        engine.stop(saveSnapshot: false)
    }

    @Test func releasingAnIdleVolumeRootIsImmediate() async throws {
        let engine = makeEngine()
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(await volumeReady(engine))

        let started = Date()
        #expect(engine.releaseVolumeRoot(volume, timeout: 2))
        #expect(Date().timeIntervalSince(started) < 1)
        #expect(engine.index.rootPaths == [base])
        #expect(names(engine, "usb").isEmpty)
        #expect(engine.status.volumeRoots.isEmpty)
        // 요청에서도 빠져, 다른 볼륨이 바뀌어 목록을 다시 줄 때까지 다시 붙지 않는다.
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(engine.index.rootPaths == [base])
        // 모르는 경로는 바로 true.
        #expect(engine.releaseVolumeRoot("/Volumes/dachsniff-not-mounted", timeout: 1))
        engine.stop(saveSnapshot: false)
    }

    @Test func releasingAVolumeRootWithAStuckReadReturnsWithinTheTimeout() async throws {
        let lister = BlockingLister(blocking: tree.fullPath("usb/photos"))
        defer { lister.release() }
        let engine = makeEngine(lister: lister)
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(lister.waitUntilEntered())
        #expect(engine.status.scanningVolumes[volume] != nil)

        let started = Date()
        let released = engine.releaseVolumeRoot(volume, timeout: 0.5)
        let elapsed = Date().timeIntervalSince(started)
        // 멈춘 읽기는 끊을 수 없으므로 확인하지 못했다고 알린다. 그래도 기다리는 시간은 넘지 않는다.
        #expect(!released)
        #expect(elapsed < 1.5)
        #expect(engine.index.rootPaths == [base])
        #expect(engine.status.scanningVolumes.isEmpty)

        // 멈췄던 읽기가 풀려도 지운 루트에 다시 넣지 않는다.
        lister.release()
        try await Task.sleep(nanoseconds: 500_000_000)
        #expect(engine.index.rootPaths == [base])
        #expect(names(engine, "usb").isEmpty)
        engine.stop(saveSnapshot: false)
    }

    /// 볼륨 목록이나 설정이 바뀌어 먼저 빠졌어도, 읽기가 남아 있으면 놓았다고 하지 않는다.
    @Test func releasingAnAlreadyDroppedRootStillWaitsForItsReads() async throws {
        let lister = BlockingLister(blocking: tree.fullPath("usb/photos"))
        defer { lister.release() }
        let engine = makeEngine(lister: lister)
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(lister.waitUntilEntered())
        engine.setVolumeRoots([])
        #expect(await eventually { engine.status.volumeRoots.isEmpty })

        #expect(!engine.releaseVolumeRoot(volume, timeout: 0.2))
        lister.release()
        #expect(engine.releaseVolumeRoot(volume, timeout: 5))
        engine.stop(saveSnapshot: false)
    }

    @Test func stopDuringAVolumeScanReturnsQuickly() async throws {
        let lister = BlockingLister(blocking: tree.fullPath("usb/photos"))
        defer { lister.release() }
        let engine = makeEngine(lister: lister)
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(lister.waitUntilEntered())

        let started = Date()
        engine.stop()
        #expect(Date().timeIntervalSince(started) < 1)
        #expect(engine.status.state == .stopped)
        #expect(engine.status.scanningVolumes.isEmpty)
    }
}
