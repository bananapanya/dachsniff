import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct VolumeListerTests {
    @Test func listsBootVolumeFirst() throws {
        let volumes = VolumeLister().volumes()
        let boot = try #require(volumes.first)

        #expect(boot.isBoot)
        #expect(boot.url.path == "/")
        #expect(boot.isLocal)
        #expect(!boot.name.isEmpty)
        #expect(volumes.filter(\.isBoot).count == 1)
    }

    @Test func readsBootVolumeCapacity() throws {
        let volumes = VolumeLister().volumes()
        let boot = try #require(volumes.first { $0.isBoot })
        let total = try #require(boot.totalCapacity)
        let available = try #require(boot.availableCapacity)

        #expect(total > 0)
        #expect(available >= 0)
    }

    @Test func skipsHiddenSystemVolumes() {
        let paths = VolumeLister().volumes().map(\.url.path)

        #expect(!paths.contains { $0.hasPrefix("/System/Volumes") })
    }

    @Test func ordersBootThenLocalThenNetworkByName() {
        let volumes = [
            VolumeInfo(url: URL(fileURLWithPath: "/Volumes/share"), name: "share", isLocal: false),
            VolumeInfo(url: URL(fileURLWithPath: "/Volumes/USB 10"), name: "USB 10", isEjectable: true),
            VolumeInfo(url: URL(fileURLWithPath: "/"), name: "Macintosh HD", isBoot: true),
            VolumeInfo(url: URL(fileURLWithPath: "/Volumes/USB 9"), name: "USB 9", isEjectable: true),
            VolumeInfo(url: URL(fileURLWithPath: "/Volumes/archive"), name: "archive", isLocal: false),
        ]

        let names = VolumeLister.ordered(volumes).map(\.name)

        #expect(names == ["Macintosh HD", "USB 9", "USB 10", "archive", "share"])
    }

    @Test func networkIsOppositeOfLocal() {
        let share = VolumeInfo(url: URL(fileURLWithPath: "/Volumes/share"), name: "share", isLocal: false)

        #expect(share.isNetwork)
    }
}
