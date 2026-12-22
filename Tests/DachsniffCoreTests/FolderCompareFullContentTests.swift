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
        #expect(result.contentCheck?.totalCount == 4)
        #expect(FolderCompareText.summary(result) == "양쪽에서 항목 13개를 비교했습니다. 내용은 4개 중 0개만 확인했습니다.")
        result.checkContents()
        // 찾은 줄도 폴더마다 이름순인 자리에 들어간다.
        #expect(Set(result.lines) == ["b 손상 내용만 다름", "z 새 파일 왼쪽에만 있음", "하위/c 손상 내용만 다름"])
        #expect(result.rows.map(\.path) == FolderCompareOutcome.order(result.rows.map(\.path)).map { result.rows[$0].path })
        #expect(Set(result.rows.map(\.id)).count == 3)
        #expect(result.contentCheck?.checkedCount == 4)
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
        #expect(result.lines == ["손상.app 내용만 다름"])
        #expect(result.rows.first?.items.left?.fileCount == 2)
    }

    /// 손상된 파일이 든 패키지를 날짜만 보고 최신이라고 하면, 온전한 쪽을 덮어쓰게 된다.
    @Test func aDamagedPackageIsNeverTheNewerOne() throws {
        let sandbox = try FolderCompareSandbox()
        for (name, contents) in [("날짜", "12345"), ("크기", "123456789"), ("고침", "54321")] {
            try sandbox.file(.left, "\(name).app/바뀜", "12345")
            try sandbox.file(.right, "\(name).app/바뀜", contents, later: 100)
            try sandbox.file(.left, "\(name).app/손상", "12345")
            try sandbox.file(.right, "\(name).app/손상", "12X45")
        }
        try sandbox.file(.left, "온전.app/바뀜", "12345")
        try sandbox.file(.right, "온전.app/바뀜", "123456789", later: 100)
        try sandbox.both("온전.app/그대로")
        var result = try sandbox.compare(checksContents: true)
        result.checkContents()
        #expect(Set(result.lines) == ["고침.app 내용만 다름", "날짜.app 내용만 다름", "크기.app 내용만 다름", "온전.app 다름 · 오른쪽이 최신"])
        for side in FolderCompareSide.allCases {
            #expect(result.rows.filter { $0.isCopiedByDefault(to: side) }.map(\.path) == (side == .left ? ["온전.app"] : []))
        }
        #expect(FolderCompareText.contentGaps(result) == nil)
    }

    @Test func aPackageWithAnUnreadableFolderIsStillRead() throws {
        let sandbox = try FolderCompareSandbox()
        for name in ["같음.app", "손상.app"] {
            try sandbox.both("\(name)/비밀/a")
            try sandbox.file(.left, "\(name)/b", "12345")
            try sandbox.file(.right, "\(name)/b", name == "같음.app" ? "12345" : "12X45")
        }
        let tuning = FolderComparer.Tuning(list: { $0.hasSuffix("비밀") ? .failure(.permissionDenied) : DirectoryScanner.list($0) })
        var result = try sandbox.compare(tuning, checksContents: true)
        result.checkContents()
        #expect(result.lines == ["손상.app 내용만 다름"])
        #expect(FolderCompareText.unreadContentsList(result) == "같음.app")
        #expect(try sandbox.compare(tuning).rows.isEmpty)
    }

    @Test func aFileEditedWhileReadingIsNotCalledDamaged() throws {
        let sandbox = try FolderCompareSandbox()
        for name in ["크기", "날짜"] { try sandbox.both(name, "12345") }
        var result = try sandbox.compare(checksContents: true)
        try sandbox.file(.left, "크기", "123456", later: 100)
        try sandbox.file(.left, "날짜", "54321", later: 100)
        result.checkContents()
        #expect(result.rows.isEmpty)
        #expect(FolderCompareText.contentGaps(result) == "2개는 그사이 바뀌어 확인하지 못했습니다.")
        #expect(FolderCompareText.noDifferences(result) == "읽은 항목 중에는 다른 것이 없습니다.")
    }

    @Test func tellsWhenAFolderGoesAwayWhileReading() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.both("a")
        let checker = FolderContentChecker(try sandbox.compare(checksContents: true)) { _, _ in }
        #expect(checker.disconnectedSide() == nil)
        try FileManager.default.moveItem(at: sandbox.right, to: sandbox.root.appendingPathComponent("옮김"))
        checker.run()
        #expect(checker.disconnectedSide() == .right)
    }

    @Test func otherDifferencesAreNotCalledDamage() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.link(.left, "링크", to: "a")
        try sandbox.link(.right, "링크", to: "b")
        try sandbox.file(.left, "파일", "12345")
        try sandbox.file(.right, "파일", "54321", later: 1)
        var result = try sandbox.compare(checksContents: true)
        result.checkContents()
        #expect(result.rows.count == 2)
        #expect(result.rows.allSatisfy { FolderCompareText.statusHelp(of: $0) == nil })
        result.releaseUnchecked()
        #expect(!result.needsContentCheck)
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
