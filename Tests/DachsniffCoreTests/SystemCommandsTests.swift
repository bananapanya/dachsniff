import Testing
import Foundation
@testable import DachsniffCore

@Suite("이동 메뉴 목적지")
struct GoDestinationTests {
    private let home = URL(fileURLWithPath: "/Users/me", isDirectory: true)

    @Test func resolvesFinderLocations() {
        #expect(GoDestination.desktop.url(home: home).path == "/Users/me/Desktop")
        #expect(GoDestination.documents.url(home: home).path == "/Users/me/Documents")
        #expect(GoDestination.downloads.url(home: home).path == "/Users/me/Downloads")
        #expect(GoDestination.home.url(home: home) == home)
        #expect(GoDestination.applications.url(home: home).path == "/Applications")
        #expect(GoDestination.utilities.url(home: home).path == "/Applications/Utilities")
        #expect(GoDestination.computer.url(home: home).path == "/Volumes")
        #expect(GoDestination.iCloudDrive.url(home: home).path == "/Users/me/Library/Mobile Documents/com~apple~CloudDocs")
    }

    @Test func menuTagsRoundTrip() {
        for destination in GoDestination.allCases {
            #expect(GoDestination(menuTag: destination.menuTag) == destination)
        }
        #expect(GoDestination(menuTag: 0) == nil)
        #expect(GoDestination(menuTag: 99) == nil)
    }

    @Test func availabilityFollowsTheFolder() {
        #expect(!GoDestination.iCloudDrive.isAvailable(home: home) { _ in false })
        #expect(GoDestination.iCloudDrive.isAvailable(home: home) { _ in true })
    }
}

@Suite("꺼낼 볼륨 고르기")
struct VolumeEjectTargetTests {
    private let usb = VolumeInfo(url: URL(fileURLWithPath: "/Volumes/USB", isDirectory: true), name: "USB", isEjectable: true, isInternal: false)
    private let nas = VolumeInfo(url: URL(fileURLWithPath: "/Volumes/nas", isDirectory: true), name: "nas", isLocal: false)
    private let boot = VolumeInfo(url: URL(fileURLWithPath: "/", isDirectory: true), name: "Macintosh HD", isBoot: true)
    private let data = VolumeInfo(url: URL(fileURLWithPath: "/Volumes/Data", isDirectory: true), name: "Data")

    private var all: [VolumeInfo] { [boot, usb, nas, data] }

    @Test func canEjectFollowsPolicy() {
        #expect(usb.canEject && nas.canEject)
        #expect(!boot.canEject && !data.canEject)
    }

    @Test func selectedVolumeRootsAreEjected() {
        let picked = VolumeEjectTarget.volumes(
            actionItems: [usb.url, URL(fileURLWithPath: "/Volumes/nas/"), data.url],
            currentFolder: URL(fileURLWithPath: "/Volumes"), ejectable: all)
        #expect(picked.map(\.name) == ["USB", "nas"])
    }

    @Test func selectionInsideAVolumeEjectsNothing() {
        let picked = VolumeEjectTarget.volumes(
            actionItems: [usb.url.appendingPathComponent("a.txt")], currentFolder: usb.url, ejectable: all)
        #expect(picked.isEmpty)
    }

    @Test func withoutSelectionTheCurrentFoldersVolumeIsEjected() {
        let inside = usb.url.appendingPathComponent("사진/2024", isDirectory: true)
        #expect(VolumeEjectTarget.volumes(actionItems: [], currentFolder: inside, ejectable: all).map(\.name) == ["USB"])
        // 이름이 앞부분만 같은 다른 폴더는 그 볼륨 안이 아니다.
        let lookalike = URL(fileURLWithPath: "/Volumes/USB2/x")
        #expect(VolumeEjectTarget.volumes(actionItems: [], currentFolder: lookalike, ejectable: all).isEmpty)
        #expect(VolumeEjectTarget.volumes(actionItems: [], currentFolder: URL(fileURLWithPath: "/Users"), ejectable: all).isEmpty)
    }

    @Test func titlesNameTheVolume() {
        #expect(VolumeEjectTarget.menuTitle(for: []) == "꺼내기")
        #expect(VolumeEjectTarget.menuTitle(for: [usb]) == "“USB” 꺼내기")
        #expect(VolumeEjectTarget.menuTitle(for: [usb, nas]) == "항목 2개 꺼내기")
    }
}

@Suite("파일 메뉴 구성")
struct FileMenuPlanTests {
    private let usb = VolumeInfo(url: URL(fileURLWithPath: "/Volumes/USB"), name: "USB", isEjectable: true)

    @Test func noItemsDisablesItemCommands() {
        let plan = FileMenuPlan(itemCount: 0, cloud: [CloudSyncInfo(state: .notDownloaded)], ejectVolumes: [])
        #expect(!plan.enablesItemCommands)
        #expect(!plan.showsCloudSection)
        #expect(plan.ejectTitle == nil)
    }

    @Test func cloudEntriesAppearOnlyWhenApplicable() {
        let local = FileMenuPlan(itemCount: 2, cloud: [.notInCloud, .notInCloud], ejectVolumes: [])
        #expect(!local.showsDownload && !local.showsEvict)

        let placeholder = FileMenuPlan(itemCount: 1, cloud: [CloudSyncInfo(state: .notDownloaded)], ejectVolumes: [])
        #expect(placeholder.showsDownload && !placeholder.showsEvict)

        let mixed = FileMenuPlan(
            itemCount: 3, cloud: [CloudSyncInfo(state: .current), CloudSyncInfo(state: .notDownloaded), .notInCloud],
            ejectVolumes: [])
        #expect(mixed.showsDownload && mixed.showsEvict)

        let busy = FileMenuPlan(itemCount: 1, cloud: [CloudSyncInfo(state: .downloading(percent: 40))], ejectVolumes: [])
        #expect(!busy.showsCloudSection)
    }

    @Test func ejectTitleNamesTheVolume() {
        #expect(FileMenuPlan(itemCount: 1, cloud: [], ejectVolumes: [usb]).ejectTitle == "“USB” 꺼내기")
    }
}

@Suite("색인 상태 문구")
struct IndexStatusTextTests {
    @Test func describesEachState() {
        var status = QuickSearchEngine.Status()
        #expect(IndexStatusText.describe(status) == "색인 준비 중")
        status.state = .loading
        #expect(IndexStatusText.describe(status) == "색인 불러오는 중…")
        var progress = IndexBuilder.Progress()
        progress.entries = 51_111
        status.state = .building(progress)
        #expect(IndexStatusText.describe(status) == "색인 중… 51,111개")
        status.state = .catchingUp
        status.entryCount = 1_234_567
        #expect(IndexStatusText.describe(status) == "변경 사항 반영 중 · 1,234,567개 항목")
        status.state = .ready
        #expect(IndexStatusText.describe(status) == "색인 완료 · 1,234,567개 항목")
        status.permissionDeniedCount = 3
        #expect(IndexStatusText.describe(status) == "색인 완료 · 1,234,567개 항목 · 읽지 못한 폴더 3개")
        #expect(IndexStatusText.progressText(status) == "색인 완료 · 1,234,567개 항목")
        status.state = .stopped
        #expect(IndexStatusText.progressText(status) == "색인 중지됨")
    }

    @Test func groupsDigits() {
        #expect(IndexStatusText.format(0) == "0")
        #expect(IndexStatusText.format(999) == "999")
        #expect(IndexStatusText.format(1000) == "1,000")
        #expect(IndexStatusText.format(-12345) == "-12,345")
    }
}

@Suite("제외 폴더 옮기기")
struct SearchSettingsMigrationTests {
    private let scratch = ScratchDefaults()

    @Test func movesLegacyFoldersOnceAndRemovesTheOldKey() {
        scratch.defaults.set(["/Users/me/Library/Caches", "/Users/me/Library/Caches/x", "/Volumes/Backup"], forKey: "legacy")
        let store = SearchSettingsStore(defaults: scratch.defaults)

        #expect(store.migrateLegacyFolders(fromKey: "legacy") == 2)
        #expect(store.excludedFolders.map(\.path) == ["/Users/me/Library/Caches", "/Volumes/Backup"])
        #expect(scratch.defaults.object(forKey: "legacy") == nil)
        #expect(store.migrateLegacyFolders(fromKey: "legacy") == 0)
    }

    @Test func keepsExistingFolders() {
        let store = SearchSettingsStore(defaults: scratch.defaults)
        store.addExcludedFolder(URL(fileURLWithPath: "/a"))
        scratch.defaults.set(["/b"], forKey: "legacy")
        store.migrateLegacyFolders(fromKey: "legacy")
        #expect(store.excludedFolders.map(\.path) == ["/a", "/b"])
    }
}

@Suite("장식 읽기 예약")
struct DecorationRequestQueueTests {
    @Test func longScrollKeepsOrderThroughCompactionAndRequeues() {
        var queue = DecorationRequestQueue<Int>(batchSize: 64)
        queue.request(Array(0..<10_000))
        var result: [Int] = []
        while queue.waitingCount > 0 {
            let batch = queue.nextBatch()
            if result.count == 6_400 {
                queue.request(Array(9_900..<11_000))
                queue.invalidate([6_400, 6_410, 6_400])
            }
            result.append(contentsOf: batch)
            queue.finish(batch)
        }
        #expect(result == Array(0..<11_000) + [6_400, 6_410])
        #expect(queue.isIdle)
        queue.request([0, 1])
        #expect(queue.nextBatch() == [0, 1])
    }

    @Test func cancellingAfterPartialDrainAllowsReusingTheQueue() {
        var queue = DecorationRequestQueue<Int>(batchSize: 2)
        queue.request(Array(0..<30))
        let batch = queue.nextBatch()
        queue.invalidate([0])
        queue.cancelWaiting()
        queue.request([0, 7, 5])
        #expect(queue.finish(batch).isEmpty)
        #expect(queue.nextBatch() == [7, 5])
        queue.finish([7, 5])
        #expect(queue.isIdle)
    }

    @Test func tagMenuWaitsUntilTheLatestReadFinishes() {
        var queue = DecorationRequestQueue<String>()
        #expect(!queue.isPending("문서"))
        queue.request(["문서"])
        #expect(queue.isPending("문서"))
        let first = queue.nextBatch()
        #expect(queue.isPending("문서"))
        queue.invalidate(first)
        queue.finish(first)
        #expect(queue.isPending("문서"))
        let second = queue.nextBatch()
        queue.finish(second)
        #expect(!queue.isPending("문서"))
    }

    @Test func batchesInRequestOrderWithoutDuplicates() {
        var queue = DecorationRequestQueue<String>(batchSize: 2)
        queue.request(["a", "b", "a", "c"])
        #expect(queue.nextBatch() == ["a", "b"])
        queue.request(["a", "d"])               // a는 읽는 중이라 다시 넣지 않는다.
        #expect(queue.nextBatch() == ["c", "d"])
        #expect(queue.nextBatch().isEmpty)
        queue.finish(["a", "b"])
        queue.finish(["c", "d"])
        #expect(queue.isIdle)
    }

    @Test func invalidatedWhileLoadingIsReadAgain() {
        var queue = DecorationRequestQueue<String>(batchSize: 10)
        queue.request(["a", "b"])
        let batch = queue.nextBatch()
        queue.invalidate(["a", "z"])
        #expect(queue.finish(batch) == ["a"])
        #expect(queue.nextBatch() == ["z", "a"])
    }

    @Test func cancelDropsWaitingOnly() {
        var queue = DecorationRequestQueue<String>(batchSize: 1)
        queue.request(["a", "b", "c"])
        let batch = queue.nextBatch()
        queue.cancelWaiting()
        #expect(queue.waitingCount == 0)
        #expect(!queue.isIdle)
        queue.finish(batch)
        #expect(queue.isIdle)
    }
}
