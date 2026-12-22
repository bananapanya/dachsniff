import Testing
import Foundation
@testable import DachsniffCore

@Suite final class PastePlannerTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    @Test func cutMarkerIsTiedToTheChangeCount() throws {
        let file = try sandbox.file("a.txt")
        let marker = CutMarker(urls: [file], changeCount: 7)

        #expect(marker.isCurrent(changeCount: 7))
        #expect(!marker.isCurrent(changeCount: 8))
        #expect(marker.contains(file))
        // 폴더 URL의 끝 "/"나 ".." 같은 표기 차이는 무시한다.
        #expect(marker.contains(URL(fileURLWithPath: sandbox.root.path + "/x/../a.txt")))
        #expect(!marker.contains(sandbox.url("b.txt")))
    }

    @Test func pastesACopyUnlessTheItemsWereCutHere() throws {
        let file = try sandbox.file("a.txt")

        // Finder나 다른 앱에서 복사한 파일, 또는 이 앱의 ⌘C.
        let copied = PastePlanner.pendingTransfer(fileURLs: [file], cut: nil, changeCount: 3, forceMove: false)
        #expect(copied == PendingTransfer(urls: [file], intent: .copy))

        // 이 앱의 ⌘X 뒤 클립보드가 그대로면 이동.
        let marker = CutMarker(urls: [file], changeCount: 3)
        let cut = PastePlanner.pendingTransfer(fileURLs: [file], cut: marker, changeCount: 3, forceMove: false)
        #expect(cut == PendingTransfer(urls: [file], intent: .move))
        #expect(cut?.clearsAfterPaste == true)

        // 그 뒤 클립보드가 바뀌었으면 잘라내기는 무효: 복사.
        let stale = PastePlanner.pendingTransfer(fileURLs: [file], cut: marker, changeCount: 4, forceMove: false)
        #expect(stale?.intent == .copy)
    }

    @Test func moveHereAlwaysMoves() throws {
        let file = try sandbox.file("a.txt")
        let transfer = PastePlanner.pendingTransfer(fileURLs: [file], cut: nil, changeCount: 1, forceMove: true)
        #expect(transfer == PendingTransfer(urls: [file], intent: .move))
    }

    @Test func nothingToPasteWhenTheClipboardHasNoLiveFiles() throws {
        let file = try sandbox.file("a.txt")
        let gone = sandbox.url("사라진.txt")

        #expect(PastePlanner.pendingTransfer(fileURLs: [], cut: nil, changeCount: 1, forceMove: false) == nil)
        #expect(PastePlanner.pendingTransfer(fileURLs: [gone], cut: nil, changeCount: 1, forceMove: false) == nil)
        // 사라진 항목만 뺀다.
        let partial = PastePlanner.pendingTransfer(fileURLs: [gone, file], cut: nil, changeCount: 1, forceMove: false)
        #expect(partial?.urls == [file])
    }

    /// 메뉴를 켤지는 모든 항목을 훑지 않고 정하지만 답은 실제 붙여넣기와 같다.
    @Test func menuValidationAgreesWithPasting() throws {
        let file = try sandbox.file("a.txt"), other = try sandbox.file("b.txt"), gone = sandbox.url("사라진.txt")
        let marker = CutMarker(urls: [file], changeCount: 3)
        var pasting = marker
        let began = pasting.beginPaste()
        #expect(began)
        for urls in [[], [gone], [file], [gone, file], [other]] {
            for cut in [nil, marker, pasting] {
                for changeCount in [3, 4] {
                    let transfer = PastePlanner.pendingTransfer(fileURLs: urls, cut: cut, changeCount: changeCount, forceMove: false)
                    #expect(PastePlanner.canTransfer(fileURLs: urls, cut: cut, changeCount: changeCount) == (transfer != nil))
                }
            }
        }
    }

    @Test func pastedTransferBecomesTheQueueOperation() async throws {
        let file = try sandbox.file("src/a.txt", "에이")
        let dest = try sandbox.folder("dest")
        let marker = CutMarker(urls: [file], changeCount: 5)
        let transfer = try #require(PastePlanner.pendingTransfer(fileURLs: [file], cut: marker, changeCount: 5, forceMove: false))

        let result = await sandbox.run(transfer.pasteOperation(into: dest))

        #expect(result.failures.isEmpty)
        #expect(sandbox.read("dest/a.txt") == "에이")
        #expect(!sandbox.exists("src/a.txt"))
    }
}
