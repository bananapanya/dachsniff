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
}
