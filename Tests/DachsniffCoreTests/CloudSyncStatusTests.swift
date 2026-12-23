import Testing
import Foundation
@testable import DachsniffCore

@Suite struct CloudSyncStatusTests {
    private func snapshot(_ change: (inout CloudResourceSnapshot) -> Void) -> CloudResourceSnapshot {
        var snapshot = CloudResourceSnapshot()
        snapshot.isUbiquitous = true
        snapshot.downloadingStatus = URLUbiquitousItemDownloadingStatus.current.rawValue
        snapshot.isUploaded = true
        change(&snapshot)
        return snapshot
    }

    @Test func nonUbiquitousItemIsNotInCloud() {
        let result = CloudSyncStatus.info(for: CloudResourceSnapshot())

        #expect(result == .notInCloud)
        #expect(!result.canEvict && !result.canDownload)
    }

    @Test func downloadedAndUploadedIsCurrent() {
        let result = CloudSyncStatus.info(for: snapshot { _ in })

        #expect(result.state == .current)
        #expect(result.canEvict)
        #expect(!result.isShared)
    }

    @Test func downloadedStatusWithoutPendingWorkIsCurrent() {
        let result = CloudSyncStatus.info(for: snapshot {
            $0.downloadingStatus = URLUbiquitousItemDownloadingStatus.downloaded.rawValue
        })

        #expect(result.state == .current)
    }

    @Test func notDownloadedPlaceholder() {
        let result = CloudSyncStatus.info(for: snapshot {
            $0.downloadingStatus = URLUbiquitousItemDownloadingStatus.notDownloaded.rawValue
        })

        #expect(result.state == .notDownloaded)
        #expect(result.canDownload && !result.canEvict)
    }

    @Test func downloadingCarriesPercent() {
        let withPercent = CloudSyncStatus.info(for: snapshot {
            $0.isDownloading = true
            $0.percentDownloaded = 42.5
            $0.downloadingStatus = URLUbiquitousItemDownloadingStatus.notDownloaded.rawValue
        })
        let withoutPercent = CloudSyncStatus.info(for: snapshot { $0.isDownloading = true })

        #expect(withPercent.state == .downloading(percent: 42.5))
        #expect(withoutPercent.state == .downloading(percent: nil))
    }

    @Test func uploadingAndWaitingToUpload() {
        let uploading = CloudSyncStatus.info(for: snapshot {
            $0.isUploading = true
            $0.isUploaded = false
            $0.percentUploaded = 10
        })
        let waiting = CloudSyncStatus.info(for: snapshot { $0.isUploaded = false })

        #expect(uploading.state == .uploading(percent: 10))
        #expect(waiting.state == .uploading(percent: nil))
        #expect(!uploading.canEvict)
    }

    @Test func unknownUploadedFlagDoesNotImplyUploading() {
        let result = CloudSyncStatus.info(for: snapshot { $0.isUploaded = nil })

        #expect(result.state == .current)
    }

    @Test func errorsWinOverProgress() {
        let download = CloudSyncStatus.info(for: snapshot {
            $0.isDownloading = true
            $0.downloadingError = "네트워크 오류"
        })
        let upload = CloudSyncStatus.info(for: snapshot {
            $0.isUploading = true
            $0.uploadingError = "공간 부족"
        })

        #expect(download.state == .error("네트워크 오류"))
        #expect(upload.state == .error("공간 부족"))
    }

    @Test func sharedIsReportedAlongsideState() {
        let current = CloudSyncStatus.info(for: snapshot { $0.isShared = true })
        let uploading = CloudSyncStatus.info(for: snapshot { $0.isShared = true; $0.isUploading = true })
        let local = CloudSyncStatus.info(for: CloudResourceSnapshot())

        #expect(current == CloudSyncInfo(state: .current, isShared: true))
        #expect(uploading.isShared)
        #expect(!local.isShared)
    }
}

@Suite final class CloudSyncReaderTests {
    private let tree: SystemTempTree
    private let reader = CloudSyncReader()

    init() throws {
        tree = try SystemTempTree()
    }

    @Test func mixedSelectionOnlyActsOnEligibleFiles() {
        let states: [CloudState] = [
            .notInCloud, .uploading(percent: 42), .current, .downloading(percent: nil),
            .error("연결 실패"), .notDownloaded,
        ]
        let selection = states.map { CloudSyncInfo(state: $0) }
        #expect(selection.filter(CloudSyncReader.Action.download.applies).map(\.state) == [.notDownloaded])
        #expect(selection.filter(CloudSyncReader.Action.evict.applies).map(\.state) == [.current])
    }

    @Test func mixedSelectionSkipsLocalFilesWithoutAnError() throws {
        let file = try tree.file("로컬.txt")
        #expect(try !reader.performIfApplicable(.download, on: file))
        #expect(try !reader.performIfApplicable(.evict, on: file))
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func plainFileIsNotInCloud() throws {
        let url = try tree.file("a.txt")

        #expect(reader.status(of: url) == .notInCloud)
        #expect(!reader.snapshot(of: url).isUbiquitous)
        #expect(reader.status(of: tree.root.appendingPathComponent("missing")) == .notInCloud)
    }

    @Test func downloadAndEvictOutsideICloudGiveKoreanError() throws {
        let url = try tree.file("a.txt")

        for (action, operation) in [
            ("내용을 iCloud에서 다운로드하지", { try self.reader.requestDownload(of: url) }),
            ("다운로드를 제거하지", { try self.reader.evict(url) }),
        ] as [(String, () throws -> Void)] {
            do {
                try operation()
                Issue.record("실패해야 함: \(action)")
            } catch let error as FileAttributeError {
                #expect(error.reason == .notSynced)
                #expect(error.errorDescription == "“a.txt” 항목의 \(action) 못했습니다. iCloud Drive에 있는 항목이 아닙니다.")
            }
        }
    }
}

@Suite final class ItemDecorationLoaderTests {
    private let tree: SystemTempTree
    private let loader = ItemDecorationLoader()

    init() throws {
        tree = try SystemTempTree()
    }

    @Test func loadsTagsAndCloudStateKeyedByURL() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let tagged = try tree.file("tagged.txt")
        let plain = try tree.file("plain.txt")
        let red = StandardTags.tag(for: .red)!
        try TagService().setTags([red, FinderTag(name: "업무")], of: tagged)

        let result = loader.load([tagged, plain])

        #expect(result.count == 2)
        #expect(result[tagged] == ItemDecoration(tags: [red, FinderTag(name: "업무")], cloud: .notInCloud))
        #expect(result[plain] == .empty)
    }

    @Test func unreadableItemsGetEmptyDecoration() {
        let missing = tree.root.appendingPathComponent("missing")

        #expect(loader.load([missing])[missing] == .empty)
    }

    @Test func cancellationReturnsPartialResult() throws {
        let urls = [try tree.file("a"), try tree.file("b"), try tree.file("c")]
        var calls = 0

        let result = loader.load(urls, isCancelled: {
            calls += 1
            return calls > 2
        })

        #expect(result.count == 2)
    }

    @Test func asyncLoadMatchesSync() async throws {
        let url = try tree.file("a.txt")

        let result = await loader.loadAsync([url])

        #expect(result == loader.load([url]))
    }
}
