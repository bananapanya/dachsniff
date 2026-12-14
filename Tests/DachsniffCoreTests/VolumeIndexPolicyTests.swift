import Foundation
import Testing
@testable import DachsniffCore

@Suite("볼륨 색인 정책")
struct VolumeIndexPolicyTests {
    private let boot = VolumeInfo(url: URL(fileURLWithPath: "/"), name: "Macintosh HD", isBoot: true)
    private let usb = VolumeInfo(
        url: URL(fileURLWithPath: "/Volumes/USB/", isDirectory: true), name: "USB",
        isEjectable: true, isRemovable: true, isInternal: false
    )
    private let other = VolumeInfo(url: URL(fileURLWithPath: "/Volumes/Windows"), name: "Windows")
    private let nas = VolumeInfo(url: URL(fileURLWithPath: "/Volumes/share"), name: "share", isLocal: false)
    private let backup = VolumeInfo(
        url: URL(fileURLWithPath: "/Volumes/Backup"), name: "Backup", isEjectable: true, isTimeMachineBackup: true
    )

    private func none(_ url: URL) -> Bool { false }

    @Test func defaultsIndexLocalNonBootVolumesButNotNetworkOnes() {
        let policy = VolumeIndexPolicy()
        #expect(policy.indexesExternalVolumes)
        #expect(!policy.indexesNetworkVolumes)
        #expect(policy.roots(for: [boot, usb, other, nas, backup], isExcluded: none) == ["/Volumes/USB", "/Volumes/Windows"])
        #expect(policy.decision(for: boot, isExcluded: none) == .boot)
        #expect(policy.decision(for: nas, isExcluded: none) == .networkDisabled)
        #expect(policy.decision(for: backup, isExcluded: none) == .timeMachineBackup)
    }

    @Test func togglesChooseLocalAndNetworkVolumesSeparately() {
        let networkOnly = VolumeIndexPolicy(indexesExternalVolumes: false, indexesNetworkVolumes: true)
        #expect(networkOnly.roots(for: [boot, usb, nas], isExcluded: none) == ["/Volumes/share"])
        #expect(networkOnly.decision(for: usb, isExcluded: none) == .externalDisabled)

        let both = VolumeIndexPolicy(indexesExternalVolumes: true, indexesNetworkVolumes: true)
        #expect(both.roots(for: [boot, usb, nas], isExcluded: none) == ["/Volumes/USB", "/Volumes/share"])
        let neither = VolumeIndexPolicy(indexesExternalVolumes: false, indexesNetworkVolumes: false)
        #expect(neither.roots(for: [boot, usb, nas], isExcluded: none).isEmpty)
    }

    @Test func excludedVolumesAndTimeMachineBackupsAreSkippedEvenWhenEnabled() {
        let both = VolumeIndexPolicy(indexesExternalVolumes: true, indexesNetworkVolumes: true)
        let excluded = { (url: URL) in url.path.hasPrefix("/Volumes/USB") }
        #expect(both.decision(for: usb, isExcluded: excluded) == .excluded)
        #expect(both.roots(for: [usb, nas, backup], isExcluded: excluded) == ["/Volumes/share"])
    }

    @Test func aRootMountedVolumeIsNeverIndexedAndDuplicatesCollapse() {
        let fakeRoot = VolumeInfo(url: URL(fileURLWithPath: "/"), name: "root")
        #expect(VolumeIndexPolicy().decision(for: fakeRoot, isExcluded: none) == .boot)
        #expect(VolumeIndexPolicy().roots(for: [usb, usb], isExcluded: none) == ["/Volumes/USB"])
        #expect(VolumeIndexPolicy.rootPath(of: usb) == "/Volumes/USB")
    }

    @Test func worksWithTheSettingsStoreExclusions() {
        let scratch = ScratchDefaults()
        withExtendedLifetime(scratch) {
            let store = SearchSettingsStore(defaults: scratch.defaults)
            store.addExcludedFolder(URL(fileURLWithPath: "/Volumes/Windows", isDirectory: true))
            #expect(store.volumeIndexPolicy.roots(for: [boot, usb, other], isExcluded: store.isExcluded) == ["/Volumes/USB"])
        }
    }
}

@Suite("볼륨 색인 설정")
struct VolumeIndexSettingsTests {
    private let scratch = ScratchDefaults()

    @Test func defaultsToExternalOnAndNetworkOff() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        #expect(store.indexesExternalVolumes)
        #expect(!store.indexesNetworkVolumes)
        #expect(store.volumeIndexPolicy == VolumeIndexPolicy())
    }

    @Test func persistsBothToggles() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        store.indexesExternalVolumes = false
        store.indexesNetworkVolumes = true

        let reloaded = SearchSettingsStore(defaults: scratch.defaults)
        #expect(!reloaded.indexesExternalVolumes)
        #expect(reloaded.indexesNetworkVolumes)
        #expect(reloaded.volumeIndexPolicy == VolumeIndexPolicy(indexesExternalVolumes: false, indexesNetworkVolumes: true))
        // 제외 폴더와 섞이지 않는다.
        #expect(reloaded.excludedFolders.isEmpty)
    }
}

@Suite("볼륨 색인 상태 문구")
struct VolumeStatusTextTests {
    private func progress(_ entries: Int) -> IndexBuilder.Progress {
        var progress = IndexBuilder.Progress()
        progress.entries = entries
        return progress
    }

    @Test func namesTheVolumeBeingScanned() {
        var status = QuickSearchEngine.Status()
        #expect(IndexStatusText.scanningVolumes(status) == nil)
        #expect(IndexStatusText.indexedVolumes(status) == nil)

        status.volumeRoots = ["/Volumes/USB"]
        status.scanningVolumes = ["/Volumes/USB": progress(12_345)]
        #expect(IndexStatusText.scanningVolumes(status) == "USB 색인 중 · 항목 12,345")
        #expect(IndexStatusText.indexedVolumes(status) == "USB(색인 중 12,345개)")
    }

    @Test func summarizesSeveralVolumesInTheirOrder() {
        var status = QuickSearchEngine.Status()
        status.volumeRoots = ["/Volumes/NAS", "/Volumes/USB", "/Volumes/Photos"]
        status.scanningVolumes = ["/Volumes/USB": progress(30_000), "/Volumes/Photos": progress(10_000)]
        #expect(IndexStatusText.scanningVolumes(status) == "USB 외 1개 볼륨 색인 중 · 항목 40,000")
        #expect(IndexStatusText.indexedVolumes(status) == "NAS, USB(색인 중 30,000개), Photos(색인 중 10,000개)")
    }

    @Test func usesTheGivenDisplayNames() {
        var status = QuickSearchEngine.Status()
        status.volumeRoots = ["/Volumes/USB 1"]
        status.scanningVolumes = ["/Volumes/USB 1": progress(5)]
        let names = ["/Volumes/USB 1": "내 USB"]
        let text = IndexStatusText.scanningVolumes(status) { names[$0] ?? IndexStatusText.volumeName(ofPath: $0) }
        #expect(text == "내 USB 색인 중 · 항목 5")
        #expect(IndexStatusText.volumeName(ofPath: "/Volumes/Data/") == "Data")
        #expect(IndexStatusText.volumeName(ofPath: "/") == "/")
    }

    @Test func baseStatusLineIsUnchangedByVolumes() {
        var status = QuickSearchEngine.Status()
        status.state = .ready
        status.entryCount = 10
        status.volumeRoots = ["/Volumes/USB"]
        status.scanningVolumes = ["/Volumes/USB": progress(3)]
        #expect(IndexStatusText.describe(status) == "색인 완료 · 10개 항목")
    }
}

@Suite("Time Machine 백업 디스크 알아보기")
struct TimeMachineVolumeTests {
    @Test func backupDatabaseFolderMarksAnHFSBackupDisk() throws {
        let tree = try TemporaryTree("timemachine")
        #expect(!TimeMachineVolume.hasBackupDatabase(tree.root))
        try tree.makeFile("Backups.backupdb")
        // 같은 이름의 파일은 표시가 아니다.
        #expect(!TimeMachineVolume.hasBackupDatabase(tree.root))
        try tree.remove("Backups.backupdb")
        try tree.makeDirectory("Backups.backupdb/Mac")
        #expect(TimeMachineVolume.hasBackupDatabase(tree.root))
        #expect(TimeMachineVolume.Checker().isBackupDestination(tree.root))
    }

    @Test func theBootVolumeIsNotABackupDisk() {
        let checker = TimeMachineVolume.Checker()
        let root = URL(fileURLWithPath: "/")
        #expect(!checker.isBackupDestination(root))
        // APFS 시동 볼륨의 역할은 "System"이다(스냅샷으로 마운트돼 있어 부모 볼륨에서 읽는다).
        #expect(checker.roles(of: root).contains("System"))
        #expect(VolumeLister().volumes().first { $0.isBoot }?.isTimeMachineBackup == false)
    }
}
