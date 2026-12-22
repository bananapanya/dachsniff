import Foundation
import Testing
@testable import DachsniffCore

/// 링크, 패키지, 소켓처럼 보통 파일과 다르게 비교하는 항목.
@Suite struct FolderCompareSpecialItemTests {
    @Test func comparesLinksByTargetWithoutFollowing() throws {
        let sandbox = try FolderCompareSandbox()
        for side in FolderCompareSide.allCases {
            try sandbox.link(side, "자기 자신", to: ".")
            try sandbox.link(side, "없는 곳", to: "어디에도/없음")
        }
        try sandbox.link(.left, "다른 곳", to: "a")
        try sandbox.link(.right, "다른 곳", to: "b")
        let result = try sandbox.compare()
        #expect(result.rows.map(\.path) == ["다른 곳"])
        #expect(result.rows.first?.status == .contentsDiffer)
        #expect(result.rows.first?.items.left?.kind == .link)
    }

    @Test func differentKindsAreShownButNeverCopied() throws {
        let sandbox = try FolderCompareSandbox()
        try sandbox.file(.left, "이름")
        try sandbox.file(.right, "이름/안의 파일")
        let result = try sandbox.compare()
        #expect(result.lines == ["이름 종류가 다름"])
        let row = try #require(result.rows.first)
        #expect(!row.canCopy(to: .left) && !row.canCopy(to: .right))
    }

    @Test func socketsAndPipesAreIgnored() throws {
        let sandbox = try FolderCompareSandbox()
        #expect(mkfifo(sandbox.url(.left, "파이프").path, 0o600) == 0)
        try sandbox.file(.left, "빈 파일", "")
        #expect(try sandbox.compare().rows.map(\.path) == ["빈 파일"])
    }

    @Test func packagesAreOneRow() throws {
        let sandbox = try FolderCompareSandbox()
        for side in FolderCompareSide.allCases {
            try sandbox.file(side, "같은 앱.app/Contents/Info.plist")
            try sandbox.file(side, "다른 앱.app/Contents/Info.plist")
        }
        try sandbox.file(.left, "다른 앱.app/Contents/MacOS/실행", "12345", later: 30)
        try sandbox.file(.right, "다른 앱.app/Contents/리소스/그림", "1")
        try sandbox.file(.left, "날짜만.app/Contents/a", "같음")
        try sandbox.file(.right, "날짜만.app/Contents/a", "같음", later: 90)
        try sandbox.file(.left, "내용도.app/Contents/a", "왼쪽", later: 10)
        try sandbox.file(.right, "내용도.app/Contents/a", "오른", later: 90)
        var result = try sandbox.compare()
        #expect(result.lines == ["날짜만.app 날짜만 다름", "내용도.app 날짜만 다름", "다른 앱.app 다름 · 왼쪽이 최신"])
        #expect(result.rows.last?.items.left?.fileCount == 2)
        result.checkContents()
        #expect(result.lines == ["내용도.app 다름 · 오른쪽이 최신", "다른 앱.app 다름 · 왼쪽이 최신"])
        // 바뀌었는지 볼 때 다시 재는 값이 비교할 때의 값과 같다.
        for row in result.rows {
            for side in FolderCompareSide.allCases {
                #expect(ItemSignature.now(at: result.url(of: row, on: side), checkpoint: {}) == row.items[side]?.signature)
            }
        }
    }

    /// 복사하다 만 백업에 나중에 `.DS_Store` 같은 파일이 생겨도 백업이 최신으로 보이지 않는다.
    @Test func leftoversDoNotMakeAPackageLookNewer() throws {
        let sandbox = try FolderCompareSandbox()
        for name in ["곡.band", "빈 백업.band"] {
            try sandbox.file(.left, "\(name)/테이크 1", "1")
            try sandbox.file(.left, "\(name)/테이크 2", "22", later: 60)
            try sandbox.file(.right, "\(name)/.DS_Store", "나중", later: 900)
            try sandbox.file(.right, "\(name)/@eaDir/썸네일", "나중", later: 900)
        }
        try sandbox.file(.right, "곡.band/테이크 1", "1")
        try sandbox.file(.right, "곡.band/._테이크 1", "속성", later: 900)
        let result = try sandbox.compare(.init(usesAttributeFiles: true))
        #expect(result.lines == ["곡.band 다름 · 왼쪽이 최신", "빈 백업.band 다름 · 왼쪽이 최신"])
        #expect(result.rows.allSatisfy { $0.isCopiedByDefault(to: .right) && !$0.isCopiedByDefault(to: .left) })
        #expect(result.rows.map { $0.items.right?.fileCount } == [1, 0])
        #expect(result.rows.first?.items.right?.size == 1)

        // 세지 않은 파일이라도 그 뒤로 바뀌면 비교할 때의 패키지가 아니다.
        let row = try #require(result.rows.first), backup = result.url(of: row, on: .right)
        #expect(ItemSignature.now(at: backup, checkpoint: {}) == row.items.right?.signature)
        try sandbox.file(.right, "곡.band/@eaDir/썸네일", "나중", later: 901)
        #expect(ItemSignature.now(at: backup, checkpoint: {}) != row.items.right?.signature)
    }

    @Test func remeasuringAFileGivesTheComparedValue() throws {
        let sandbox = try FolderCompareSandbox()
        let source = try sandbox.file(.left, "원본", String(repeating: "압축이 잘 되는 내용 ", count: 5000))
        // 시스템이 압축해 둔 파일도 크기를 같은 방법으로 읽는다.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["--hfsCompression", source.path, sandbox.url(.left, "압축").path]
        try process.run()
        process.waitUntilExit()
        try sandbox.link(.left, "링크", to: "원본")
        let result = try sandbox.compare()
        #expect(result.rows.count == 3)
        for row in result.rows {
            #expect(ItemSignature.now(at: result.url(of: row, on: .left), checkpoint: {}) == row.items.left?.signature)
        }
        #expect(result.rows.first { $0.path == "압축" }?.items.left?.size == result.rows.first { $0.path == "원본" }?.items.left?.size)
    }
}
