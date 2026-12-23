import Foundation
import Testing
@testable import DachsniffCore

/// 비교 결과를 늘어놓고 골라 보이는 방법.
@Suite struct FolderCompareOrderTests {
    @Test func sortsLikeFinderFolderByFolder() {
        let paths = ["b/파일 10", "a 2", "b/파일 9", "a/z", "a/안/x", "a10", "a2", "c"]
        let sorted = FolderCompareOutcome.order(paths).map { paths[$0] }
        #expect(sorted == ["a/안/x", "a/z", "a 2", "a2", "a10", "b/파일 9", "b/파일 10", "c"]
            || sorted == ["a/z", "a/안/x", "a 2", "a2", "a10", "b/파일 9", "b/파일 10", "c"])
        #expect(Set(sorted) == Set(paths))
    }

    // MARK: - 골라 보기와 정렬

    @Test func filtersAndSortsRows() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "a", "1")
        try sandbox.file(.right, "b", "22", later: 100)
        try sandbox.file(.left, "c", "333", later: 200)
        try sandbox.file(.right, "c", "4444")
        try sandbox.file(.left, "d", "55555")
        try sandbox.folder(.right, "d")
        let comparison = try sandbox.compare()
        func names(_ filter: FolderCompareFilter, _ key: FolderCompareSort.Key = .path, ascending: Bool = true) -> String {
            comparison.rows(filter, sortedBy: .init(key: key, ascending: ascending)).map(\.path).joined()
        }
        #expect(FolderCompareFilter.allCases.map { names($0) } == ["abcd", "a", "b", "cd"])
        #expect(FolderCompareFilter.allCases.map(comparison.count) == [4, 1, 1, 2])
        #expect(names(.all, ascending: false) == "dcba")
        // 그쪽에 없는 항목은 어느 방향이든 끝에 둔다.
        #expect(names(.all, .leftSize) == "acdb")
        #expect(names(.all, .leftSize, ascending: false) == "dcab")
        #expect(names(.all, .rightSize, ascending: false) == "cbda")
        #expect(names(.different, .leftDate, ascending: false) == "cd")
        #expect(names(.all, .status) == "abcd")
        #expect(names(.all, .status, ascending: false) == "dcba")
    }

    @Test func describesFoldersThatExistOnOneSide() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "사진/a")
        try sandbox.file(.left, "사진/하위/b")
        try sandbox.folder(.right, "빈 폴더")
        #expect(Set(try sandbox.compare().rows.map(FolderCompareText.status)) == ["왼쪽에만 있음 · 파일 2개", "오른쪽에만 있음"])
        #expect(FolderCompareText.filter(.onlyRight, count: 1234) == "오른쪽에만 1,234")
    }

    @Test func findsRowsByNameAndAddsTheirSizes() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "부산 여행/바다.mov", "12345")
        try sandbox.file(.left, "부산 여행/바다.jpg", "123")
        try sandbox.file(.right, "부산 여행/메모", "1")
        try sandbox.file(.right, "바다", "22")
        let rows = try sandbox.compare().rows
        func names(_ text: String) -> [String] { rows.matching(FolderNameFilter(text)).map(\.path) }
        #expect(names("").count == rows.count)
        #expect(names("부산 MOV") == ["부산 여행/바다.mov"])
        #expect(Set(names("ㅂㄷ")) == ["바다", "부산 여행/바다.mov", "부산 여행/바다.jpg"])
        #expect(names("서울").isEmpty)
        #expect(rows.bytes(on: .left) == 8 && rows.bytes(on: .right) == 3)
        #expect(FolderCompareText.copyButton(to: .left, count: 0, bytes: 5) == "왼쪽으로 복사")
        #expect(FolderCompareText.copyButton(to: .left, count: 1200) == "왼쪽으로 1,200개 복사")
        #expect(FolderCompareText.copyButton(to: .right, count: 2, bytes: 5_000_000)
            == "오른쪽으로 2개 복사 (\(BrowserStatusText.bytes(5_000_000)))")
    }

    @Test func doesNotCallAFileNewerThanAFolder() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "a", "1")
        try sandbox.folder(.right, "a")
        let row = try #require(try sandbox.compare().rows.first)
        #expect(row.status == .kindsDiffer && row.newerSide == nil)
    }

    @Test func showsTheRemainingTimeWhileReading() {
        var progress = FolderContentChecker.Progress()
        progress.checkedCount = 3
        progress.totalCount = 1200
        #expect(!FolderCompareText.progress(progress, isFull: true).contains("남음"))
        #expect(FolderCompareText.progress(progress, isFull: true, remainingSeconds: 180).hasSuffix(" · 약 3분 남음"))
    }
}
