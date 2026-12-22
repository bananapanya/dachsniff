import Testing
import Foundation
@testable import DachsniffCore

/// 폴더를 여는 데 오래 걸리는 볼륨(잠든 외장 디스크, 느린 네트워크 볼륨).
@Suite final class QuickSearchSlowVolumeTests {
    private let tree: TemporaryTree
    private let volume: String

    init() throws {
        tree = try TemporaryTree("slow-volume")
        volume = tree.fullPath("usb")
        try tree.makeDirectory("base")
        try tree.makeFile("usb/photos/trip.jpg")
    }

    private func makeReadyEngine(_ lister: BlockingLister, openTimeout: TimeInterval? = nil) async -> QuickSearchEngine {
        let engine = QuickSearchEngine(configuration: .init(roots: [tree.fullPath("base")], eventLatency: 0.05))
        engine.directoryLister = lister.list
        if let openTimeout { engine.volumeOpenTimeout = openTimeout }
        engine.start()
        #expect(await eventually { engine.status.state == .ready })
        engine.setVolumeRoots([volume])
        #expect(lister.waitUntilEntered())
        return engine
    }

    @Test func aSleepingVolumeIsWaitedForInsteadOfSetAside() async throws {
        let lister = BlockingLister(blocking: volume)
        defer { lister.release() }
        let engine = await makeReadyEngine(lister)

        // 기본 루트라면 2초 뒤에 그 폴더를 빼고 끝낸다.
        let gaveUp = await eventually(timeout: 2.6) {
            engine.status.blockedCount > 0 || engine.status.scanningVolumes.isEmpty
        }
        #expect(!gaveUp)
        lister.release()

        #expect(await eventually { engine.status.scanningVolumes.isEmpty })
        #expect(engine.index.lookup(path: tree.fullPath("usb/photos/trip.jpg")) != nil)
        engine.stop()
    }

    @Test func releasingWaitsForAFolderStillOpeningAfterTheScanEnded() async throws {
        let lister = BlockingLister(blocking: tree.fullPath("usb/photos"))
        defer { lister.release() }
        // 훑기가 그 폴더를 빼고 먼저 끝나게 한다.
        let engine = await makeReadyEngine(lister, openTimeout: 0.05)
        #expect(await eventually { engine.status.scanningVolumes.isEmpty })
        #expect(engine.status.blockedPaths == [tree.fullPath("usb/photos")])

        #expect(!engine.releaseVolumeRoot(volume, timeout: 0.2))
        lister.release()
        #expect(engine.releaseVolumeRoot(volume, timeout: 5))
        engine.stop()
    }
}
