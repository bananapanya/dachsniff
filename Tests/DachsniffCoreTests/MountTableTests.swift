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

    /// 잠든 외장 디스크는 답하는 데 몇 초가 걸린다. 창을 띄우기 전이라 탭이 여럿이어도 모두 합쳐 잠깐만 기다린다.
    @Test func sleepingDiskDoesNotHoldUpLaunch() {
        let mounts = MountTable(volumes: [.init(path: "/", isLocal: true), .init(path: "/Volumes/USB", isLocal: true)])
        let release = DispatchSemaphore(value: 0)
        defer { (0..<8).forEach { _ in release.signal() } }
        let mayExist = PaneLayout.directoryMayExist(mounts: mounts, waitLimit: 0.2) { _ in release.wait(); return false }
        let started = ProcessInfo.processInfo.systemUptime
        for tab in 0..<8 { #expect(mayExist(URL(fileURLWithPath: "/Volumes/USB/\(tab)", isDirectory: true))) }
        #expect(ProcessInfo.processInfo.systemUptime - started < 1.5)
    }

    /// 깨어 있는 외장 디스크에서는 사라진 폴더를 지금까지처럼 알아본다.
    @Test func awakeDiskStillReportsMissingFolders() {
        let mounts = MountTable(volumes: [.init(path: "/", isLocal: true), .init(path: "/Volumes/USB", isLocal: true)])
        let mayExist = PaneLayout.directoryMayExist(mounts: mounts, waitLimit: 5) { $0.lastPathComponent == "있음" }
        #expect(mayExist(URL(fileURLWithPath: "/Volumes/USB/있음", isDirectory: true)))
        #expect(!mayExist(URL(fileURLWithPath: "/Volumes/USB/없음", isDirectory: true)))
    }
}
