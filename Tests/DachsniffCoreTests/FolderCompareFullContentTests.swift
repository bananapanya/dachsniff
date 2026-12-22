import Foundation
import Testing
@testable import DachsniffCore

/// 크기와 수정일이 같은 파일까지 읽는 비교.
@Suite struct FolderCompareFullContentTests {
    @Test func findsDamageThatSizeAndDateHide() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.both("a 같음", "12345")
        try sandbox.file(.left, "b 손상", "12345")
        try sandbox.file(.right, "b 손상", "12X45")
        try sandbox.file(.left, "하위/c 손상", "12345")
        try sandbox.file(.right, "하위/c 손상", "1234X")
        try sandbox.file(.left, "d 날짜만", "12345")
        try sandbox.file(.right, "d 날짜만", "12345", later: 100)
        try sandbox.file(.left, "z 새 파일")
        try sandbox.both("빈 파일", "")
        #expect(try sandbox.compareContents().lines == ["z 새 파일 왼쪽에만 있음"])

        var result = try sandbox.compare(checksContents: true)
        // 읽어 보기 전에는 줄로 보이지 않는다.
        #expect(result.lines == ["d 날짜만 날짜만 다름", "z 새 파일 왼쪽에만 있음"])
        #expect(result.needsContentCheck)
        #expect(result.contentCheck?.totalCount == 3)
        #expect(FolderCompareText.summary(result) == "양쪽에서 항목 13개를 비교했습니다. 내용은 3개 중 0개만 확인했습니다.")
        result.checkContents()
        // 찾은 줄도 폴더마다 이름순인 자리에 들어간다.
        #expect(Set(result.lines) == ["b 손상 내용이 다름", "z 새 파일 왼쪽에만 있음", "하위/c 손상 내용이 다름"])
        #expect(result.rows.map(\.path) == FolderCompareOutcome.order(result.rows.map(\.path)).map { result.rows[$0].path })
        #expect(Set(result.rows.map(\.id)).count == 3)
        #expect(result.contentCheck?.checkedCount == 3)
        #expect(FolderCompareText.summary(result) == "양쪽에서 항목 13개를 내용까지 비교했습니다.")

        // 어느 쪽이 손상됐는지 모르므로 직접 골라야만 바꾼다.
        let damaged = try #require(result.rows.first { $0.path == "b 손상" })
        #expect(damaged.newerSide == nil)
        #expect(FolderCompareText.statusHelp(of: damaged) != nil)
        for side in FolderCompareSide.allCases {
            #expect(!damaged.isCopiedByDefault(to: side))
            #expect(result.copyPlan(to: side, rows: [damaged]).replacementCount == 1)
        }
    }

    @Test func looksInsidePackages() throws {
        let sandbox = try FolderCompareSandbox()
        for name in ["같음.app", "손상.app"] {
            try sandbox.both("\(name)/Contents/Info.plist", "plist")
            try sandbox.file(.left, "\(name)/Contents/MacOS/실행", "12345")
            try sandbox.file(.right, "\(name)/Contents/MacOS/실행", name == "같음.app" ? "12345" : "12X45")
        }
        #expect(try sandbox.compareContents().rows.isEmpty)
        var result = try sandbox.compare(checksContents: true)
        #expect(result.rows.isEmpty)
        // 패키지는 하나로 센다.
        #expect(result.contentCheck?.totalCount == 2)
        result.checkContents()
        #expect(result.lines == ["손상.app 내용이 다름"])
        #expect(result.rows.first?.items.left?.fileCount == 2)
    }

    @Test func aPackageWithAnotherDateIsReadWhole() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "앱.app/날짜", "12345")
        try sandbox.file(.right, "앱.app/날짜", "12345", later: 100)
        try sandbox.file(.left, "앱.app/손상", "12345")
        try sandbox.file(.right, "앱.app/손상", "12X45")
        #expect(try sandbox.compareContents().rows.isEmpty)
        var result = try sandbox.compare(checksContents: true)
        #expect(result.lines == ["앱.app 날짜만 다름"])
        result.checkContents()
        #expect(result.lines == ["앱.app 다름 · 오른쪽이 최신"])
    }

    @Test func neverCallsUnreadContentsTheSame() throws {
        let sandbox = try FolderCompareSandbox()
        for name in ["a", "b"] { try sandbox.both(name) }
        var result = try sandbox.compare(checksContents: true)
        #expect(FolderCompareText.noDifferences(result) == "지금까지 확인한 항목 중에는 다른 것이 없습니다.")
        try FileManager.default.removeItem(at: sandbox.url(.right, "b"))
        result.checkContents()
        #expect(result.rows.isEmpty)
        #expect(result.contentCheck?.unreadCount == 1)
        #expect(FolderCompareText.unreadContentsList(result) == "b")
        #expect(FolderCompareText.summary(result) == "양쪽에서 항목 4개를 내용까지 비교했습니다. 1개는 내용을 읽지 못했습니다.")
        #expect(FolderCompareText.noDifferences(result) == "읽은 항목 중에는 다른 것이 없습니다.")
        #expect(FolderCompareText.noDifferences(try sandbox.compareContents()) != "")
    }
}
