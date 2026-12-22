import Testing
import Foundation
@testable import DachsniffCore

/// 갱신기가 떼어 낼 수 있는 루트(볼륨 루트)의 변화를 전체 다시 색인으로 바꾸지 않는지.
@Suite final class IndexUpdaterDetachableRootTests {
    private let tree: TemporaryTree
    private let index = FileIndex()
    private let updater: IndexUpdater
    private let base: String
    private let volume: String
    private var nextID: UInt64 = 100

    init() throws {
        tree = try TemporaryTree("updater-volume")
        try tree.makeFile("base/one.txt")
        try tree.makeFile("vol/sub/two.txt")
        base = tree.fullPath("base")
        volume = tree.fullPath("vol")
        IndexBuilder(index: index, exclusions: .none).build(roots: [base, volume])
        updater = IndexUpdater(index: index, exclusions: .none, lastEventID: 99)
        updater.detachableRoots = [volume]
    }

    private func event(_ path: String, _ flags: FileEventFlags) -> FileEvent {
        nextID += 1
        return FileEvent(path: path, flags: flags, id: nextID)
    }

    @Test func aRescanOfTheVolumeRootIsHandedBackInsteadOfRebuilding() {
        let outcome = updater.apply([event(volume, [.mustScanSubDirs])])
        #expect(!outcome.needsRebuild)
        #expect(outcome.rootsToRescan == [volume])
        #expect(outcome.lostRoots.isEmpty)
    }

    @Test func aRescanAboveBothRootsCoversTheVolume() {
        let inside = event(volume + "/sub", .mustScanSubDirs)
        var events = [event(tree.path, .mustScanSubDirs), event(volume, .mustScanSubDirs), inside]
        #expect(updater.takeLargeRescans(from: &events))
        #expect(events == [inside])
        // 볼륨만 다시 훑으라면 전체를 다시 색인하지 않는다.
        events = [event(volume, .mustScanSubDirs)]
        #expect(!updater.takeLargeRescans(from: &events) && events.count == 1)
    }

    @Test func anUnmountedOrDeletedVolumeRootIsReportedLost() throws {
        var outcome = updater.apply([event(volume, [.unmount])])
        #expect(!outcome.needsRebuild)
        #expect(outcome.lostRoots == [volume])

        try FileManager.default.removeItem(atPath: volume)
        outcome = updater.apply([event(volume, [.rootChanged])])
        #expect(!outcome.needsRebuild)
        #expect(outcome.lostRoots == [volume])

        outcome = updater.apply([event(volume, [.removed, .isDirectory])])
        #expect(!outcome.needsRebuild)
        #expect(outcome.lostRoots == [volume])
    }

    @Test func theBaseRootStillRebuilds() {
        let outcome = updater.apply([event(base, [.rootChanged])])
        #expect(outcome.needsRebuild)
        #expect(outcome.lostRoots.isEmpty)
    }

    @Test func changesUnderTheVolumeRootUpdateItsTree() throws {
        try tree.makeFile("vol/sub/three.txt")
        updater.apply([event(tree.fullPath("vol/sub/three.txt"), [.created, .isFile])])
        #expect(index.lookup(path: tree.fullPath("vol/sub/three.txt")) != nil)
    }
}
