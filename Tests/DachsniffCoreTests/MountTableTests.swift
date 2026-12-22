import Foundation
import Testing
@testable import DachsniffCore

@Suite("붙어 있는 볼륨")
struct MountTableTests {
    typealias F = PaneFixture

    private let table = MountTable(volumes: [
        .init(path: "/", isLocal: true), .init(path: "/System/Volumes/Data", isLocal: true),
        .init(path: "/Volumes/NAS", isLocal: false), .init(path: "/Users/me/share", isLocal: false),
    ])

    private func canCheck(_ path: String) -> Bool {
        table.canCheck(URL(fileURLWithPath: path, isDirectory: true))
    }

    @Test func checksOnlyWhatAnswersNow() {
        #expect(canCheck("/Users/me"))
        #expect(canCheck("/Users/me/shared"))
        #expect(!canCheck("/Users/me/share/a"))
        #expect(!canCheck("/Volumes/NAS/project"))
        #expect(!canCheck("/Volumes/dachsniff-not-mounted-\(UUID().uuidString)/project"))
    }

    @Test func currentTableHasTheBootVolume() {
        #expect(MountTable.current().canCheck(URL(fileURLWithPath: "/", isDirectory: true)))
        #expect(MountTable.current().canCheck(FileManager.default.temporaryDirectory))
    }

    @Test func tabsOfDetachedVolumesSurviveLaunch() {
        let detached = URL(fileURLWithPath: "/Volumes/dachsniff-not-mounted-\(UUID().uuidString)/project", isDirectory: true)
        let missing = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)", isDirectory: true)
        let windows = [detached, missing].map { WindowState(layout: PaneLayout(url: $0)) }

        let state = WorkspaceState.restored(from: WorkspaceState(windows: windows), fallbackURL: F.home)

        #expect(state.windows.map(\.layout.activeTab.url) == [detached, F.home])
    }
}
