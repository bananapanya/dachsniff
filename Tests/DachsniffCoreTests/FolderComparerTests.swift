import Foundation
import Testing
@testable import DachsniffCore

@Suite struct FolderComparerTests {
    @Test func identicalFoldersHaveNoRows() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.both("a.txt")
        try sandbox.both("하위/b.txt")
        let result = try sandbox.compare()
        #expect(result.rows.isEmpty)
        #expect(result.examinedCount == 6)
        #expect(result.unreadCount == 0)
        #expect(!result.needsContentCheck)
    }

    @Test func findsItemsOnOneSideAndFoldsWholeFolders() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.both("공통/같음.txt")
        try sandbox.file(.left, "공통/새 파일.txt", "12345")
        try sandbox.file(.left, "사진/2024/a.jpg", "123", later: 50)
        try sandbox.file(.left, "사진/b.jpg", "1234567")
        try sandbox.folder(.right, "빈 폴더")
        let result = try sandbox.compare()
        #expect(result.lines == ["공통/새 파일.txt 왼쪽에만 있음", "빈 폴더 오른쪽에만 있음", "사진 왼쪽에만 있음 · 파일 2개"])
        let photos = try #require(result.rows.last)
        #expect(photos.items.right == nil)
        // 폴더 한 줄에 안의 크기, 파일 수, 가장 최근 날짜를 합친다.
        let date = Int64(FolderCompareSandbox.date.timeIntervalSince1970)
        #expect(photos.items.left?.kind == .folder)
        #expect(photos.items.left?.size == 10)
        #expect(photos.items.left?.fileCount == 2)
        #expect(photos.items.left?.modified == date + 50)
        #expect(result.rows[1].items.right?.fileCount == 0)
        #expect(result.url(of: photos, on: .right).path == sandbox.url(.right, "사진").path)
    }

    @Test func differentSizeIsDifferentAndTellsTheNewerSide() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "a", "길어진 내용", later: 60)
        try sandbox.file(.right, "a", "내용")
        try sandbox.file(.left, "b", "내용")
        try sandbox.file(.right, "b", "길어진 내용", later: 60)
        try sandbox.file(.left, "c", "내용")
        try sandbox.file(.right, "c", "날짜는 같지만 크기가 다름", later: 1)
        let result = try sandbox.compare()
        #expect(result.lines == ["a 다름 · 왼쪽이 최신", "b 다름 · 오른쪽이 최신", "c 내용이 다름"])
        #expect(!result.needsContentCheck)
    }

    @Test func sameSizeWithAnotherDateIsDecidedByContents() throws {
        let sandbox = try FolderCompareSandbox()
        let long = String(repeating: "가나다라", count: 400_000)
        try sandbox.file(.left, "같은 큰 파일", long)
        try sandbox.file(.right, "같은 큰 파일", long, later: 100)
        try sandbox.file(.left, "끝만 다름", long + "가")
        try sandbox.file(.right, "끝만 다름", long + "나", later: 100)
        try sandbox.file(.left, "빈 파일", "")
        try sandbox.file(.right, "빈 파일", "", later: 100)
        var result = try sandbox.compare()
        #expect(result.lines == ["같은 큰 파일 날짜만 다름", "끝만 다름 날짜만 다름"])
        #expect(result.needsContentCheck)
        result.checkContents()
        #expect(result.lines == ["끝만 다름 다름 · 오른쪽이 최신"])
        #expect(!result.needsContentCheck)
    }

    @Test func unreadableContentsStayUndecided() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "a")
        let gone = try sandbox.file(.right, "a", later: 100)
        var result = try sandbox.compare()
        try FileManager.default.removeItem(at: gone)
        result.checkContents()
        #expect(result.lines == ["a 날짜만 다름"])
    }

    /// 옛 글꼴처럼 내용이 모두 리소스 포크에 있는 파일은 크기가 0이다.
    @Test func emptyLookingFilesMayDifferInTheirResourceFork() throws {
        let sandbox = try FolderCompareSandbox()
        func font(_ side: FolderCompareSide, _ name: String, _ fork: String, later: TimeInterval) throws {
            let url = try sandbox.file(side, name, "")
            let status = fork.withCString { setxattr(url.path, XATTR_RESOURCEFORK_NAME, $0, strlen($0), 0, 0) }
            try #require(status == 0)
            try sandbox.setDate(url, later: later)
        }
        try font(.left, "같은 글꼴", "fork", later: 0)
        try font(.right, "같은 글꼴", "fork", later: 100)
        try font(.left, "다른 글꼴", "longer fork", later: 100)
        try font(.right, "다른 글꼴", "fork", later: 0)
        #expect(try sandbox.compareContents().lines == ["다른 글꼴 다름 · 왼쪽이 최신"])
    }

    @Test func datesMayBeOffByTwoSecondsOnFAT() throws {
        let sandbox = try FolderCompareSandbox()
        for (name, seconds) in [("a", 1.0), ("b", 2), ("c", 3)] {
            try sandbox.file(.left, name)
            try sandbox.file(.right, name, later: seconds)
        }
        #expect(try sandbox.compare().rows.map(\.path) == ["a", "b", "c"])
        #expect(try sandbox.compare(.init(dateTolerance: 2)).rows.map(\.path) == ["c"])
    }

    // MARK: - 이름

    @Test func includesHiddenFilesButNotSystemLeftovers() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, ".gitignore")
        try sandbox.file(.left, ".DS_Store")
        try sandbox.file(.right, "하위/.DS_Store")
        try sandbox.folder(.left, "하위")
        try sandbox.file(.right, "하위/@eaDir/썸네일.jpg")
        #expect(try sandbox.compare().lines == [".gitignore 왼쪽에만 있음"])
    }

    @Test func matchesNamesAcrossNormalizationAndCase() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "한글.txt".precomposedStringWithCanonicalMapping)
        try sandbox.file(.right, "한글.txt".decomposedStringWithCanonicalMapping)
        try sandbox.file(.left, "Photos/New.jpg")
        try sandbox.file(.left, "Photos/IMG.JPG")
        try sandbox.file(.right, "photos/img.jpg")
        let result = try sandbox.compare(.init(ignoresCase: true))
        #expect(result.lines == ["Photos/New.jpg 왼쪽에만 있음"])
        // 놓일 자리는 다른 쪽 폴더의 표기를 따른다.
        #expect(result.rows.first?.paths == BothSides(left: "Photos/New.jpg", right: "photos/New.jpg"))
        #expect(try sandbox.compare(.init(ignoresCase: false)).lines == ["photos 오른쪽에만 있음 · 파일 1개", "Photos 왼쪽에만 있음 · 파일 2개"])
    }

    @Test func attributeFilesFollowTheirOwner() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.both("a")
        try sandbox.file(.right, "._a", "속성")
        try sandbox.file(.right, "._홀로", "주인이 없음")
        #expect(try sandbox.compare(.init(usesAttributeFiles: true)).rows.map(\.path) == ["._홀로"])
        // 한글과 영문의 순서는 언어 설정에 따라 다르다.
        #expect(Set(try sandbox.compare(.init(usesAttributeFiles: false)).rows.map(\.path)) == ["._a", "._홀로"])
    }

    @Test func pairsNamesByTheClosestSpelling() {
        let composed = "가".precomposedStringWithCanonicalMapping, decomposed = "가".decomposedStringWithCanonicalMapping
        // 정규화를 구분하는 볼륨에는 두 표기가 함께 있을 수 있다.
        let both = FolderCompareNames.match(
            BothSides(left: [composed, decomposed], right: [decomposed, composed]), ignoringCase: true)
        #expect(Set(both.pairs) == [BothSides(left: 0, right: 1), BothSides(left: 1, right: 0)])
        let cases = FolderCompareNames.match(BothSides(left: ["A", "b"], right: ["a", "A", "B"]), ignoringCase: true)
        #expect(Set(cases.pairs) == [BothSides(left: 0, right: 1), BothSides(left: 1, right: 2)])
        #expect(cases.onlyRight == [0])
        let exact = FolderCompareNames.match(BothSides(left: ["A"], right: ["a"]), ignoringCase: false)
        #expect(exact == .init(pairs: [], onlyLeft: [0], onlyRight: [0]))
    }

    @Test func skipsManagementFoldersOnlyAtTheVolumeRoot() {
        let names = [".Trashes", "#recycle", "사진", "._사진", ".DS_Store"]
        func compared(root: Bool, attributes: Bool) -> [Bool] {
            FolderCompareNames.isCompared(names, atVolumeRoot: root, hidesAttributeFiles: attributes)
        }
        #expect(compared(root: true, attributes: true) == [false, false, true, false, false])
        #expect(compared(root: false, attributes: false) == [true, true, true, true, false])
    }

    // MARK: - 비교할 수 없는 것

    @Test func unreadableFoldersAreNotReportedAsMissing() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "비밀/a")
        try sandbox.file(.right, "비밀/a")
        try sandbox.file(.left, "b")
        // 폴더째 못 읽었거나, 안의 항목 일부를 읽지 못했다.
        let failures: [Result<DirectoryListing, DirectoryScanner.Failure>] = [.failure(.permissionDenied), .success(incompleteListing)]
        for failure in failures {
            let result = try sandbox.compare(.init(list: failing("right/비밀", with: failure)))
            #expect(result.lines == ["b 왼쪽에만 있음"])
            #expect(result.unread == [.init(side: .right, path: "비밀")])
            #expect(FolderCompareText.summary(result).contains("읽지 못한 폴더 1개"))
            #expect(FolderCompareText.unreadList(result) == "오른쪽: 비밀")
        }
    }

    private var incompleteListing: DirectoryListing {
        var listing = DirectoryListing()
        listing.lacksEntries = true
        return listing
    }

    /// 경로가 `suffix`로 끝나는 폴더만 읽지 못하는 디스크.
    private func failing(
        _ suffix: String, with failure: Result<DirectoryListing, DirectoryScanner.Failure>
    ) -> (String) -> Result<DirectoryListing, DirectoryScanner.Failure> {
        { $0.hasSuffix(suffix) ? failure : DirectoryScanner.list($0) }
    }

    @Test func refusesTheSameOrMissingFolder() throws {
        let sandbox = try FolderCompareSandbox()
        let link = sandbox.root.appendingPathComponent("왼쪽으로 가는 링크")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.left)
        #expect(throws: FolderComparer.Failure.sameFolder) { try FolderComparer(left: sandbox.left, right: link).run() }
        let missing = sandbox.root.appendingPathComponent("없음")
        #expect(throws: FolderComparer.Failure.notFound(.right)) { try FolderComparer(left: sandbox.left, right: missing).run() }
        let file = try sandbox.file(.left, "파일")
        #expect(throws: FolderComparer.Failure.notFound(.left)) { try FolderComparer(left: file, right: sandbox.right).run() }
        #expect(throws: FolderComparer.Failure.permissionDenied(.right)) {
            try sandbox.compare(.init(list: failing("/right", with: .failure(.permissionDenied))))
        }
    }

    @Test func aLinkedRootWorksAndKeepsTheChosenPath() throws {
        let sandbox = try FolderCompareSandbox()
        let link = sandbox.root.appendingPathComponent("링크")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sandbox.right)
        try sandbox.file(.right, "a")
        let result = try #require(try FolderComparer(left: sandbox.left, right: link).run())
        let row = try #require(result.rows.first)
        #expect(result.url(of: row, on: .right).path == link.path + "/a")
    }

    @Test func leavesOutTheOtherFolderWhenItIsInside() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "a")
        let backup = try sandbox.folder(.left, "보관/백업")
        try sandbox.file(.left, "보관/백업/a")
        let result = try #require(try FolderComparer(left: sandbox.left, right: backup).run())
        // 백업을 담은 폴더는 보이지만, 백업의 내용은 세지 않는다.
        #expect(result.lines == ["보관 왼쪽에만 있음"])
        #expect(result.rows.first?.items.left?.fileCount == 0)
    }

    @Test func cancellingReturnsNothing() throws {
        let sandbox = try FolderCompareSandbox()
        for index in 0..<50 { try sandbox.file(.left, "폴더 \(index)/a") }
        let cancellation = SearchCancellation()
        cancellation.cancel()
        #expect(try FolderComparer(left: sandbox.left, right: sandbox.right, cancellation: cancellation).run() == nil)
    }
}
