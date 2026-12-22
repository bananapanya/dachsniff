import Foundation
import Testing
@testable import DachsniffCore

/// 폴더 비교 시험용 임시 폴더 둘(`left`, `right`).
final class FolderCompareSandbox {
    static let date = Date(timeIntervalSince1970: 1_750_000_000)

    let root: URL
    var left: URL { root.appendingPathComponent("left", isDirectory: true) }
    var right: URL { root.appendingPathComponent("right", isDirectory: true) }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dachsniff-compare-\(UUID().uuidString)", isDirectory: true)
        for folder in [left, right] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    deinit { FileSystemPrimitives.removeTemporaryTree(root) }

    func url(_ side: FolderCompareSide, _ path: String) -> URL {
        (side == .left ? left : right).appendingPathComponent(path)
    }

    /// - Parameter later: 기준 날짜에서 몇 초 뒤에 바뀐 것으로 할지.
    @discardableResult
    func file(_ side: FolderCompareSide, _ path: String, _ contents: String = "내용", later: TimeInterval = 0) throws -> URL {
        let url = url(side, path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        try setDate(url, later: later)
        return url
    }

    /// 양쪽에 같은 파일을 만든다.
    func both(_ path: String, _ contents: String = "내용") throws {
        for side in FolderCompareSide.allCases { try file(side, path, contents) }
    }

    @discardableResult
    func folder(_ side: FolderCompareSide, _ path: String) throws -> URL {
        let url = url(side, path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func link(_ side: FolderCompareSide, _ path: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(atPath: url(side, path).path, withDestinationPath: target)
    }

    func setDate(_ url: URL, later: TimeInterval) throws {
        let date = Self.date.addingTimeInterval(later)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    func compare(_ tuning: FolderComparer.Tuning = .init(), checksContents: Bool = false) throws -> FolderComparison {
        let comparer = FolderComparer(left: left, right: right, checksContents: checksContents)
        comparer.tuning = tuning
        return try #require(try comparer.run())
    }

    /// 내용까지 확인한 결과.
    func compareContents() throws -> FolderComparison {
        var comparison = try compare()
        comparison.checkContents()
        return comparison
    }
}

extension FolderComparison {
    /// "경로 상태" 꼴의 줄 목록.
    var lines: [String] { rows.map { "\($0.path) \(FolderCompareText.status(of: $0))" } }

    mutating func checkContents() {
        let lock = NSLock()
        var results: [Int: FolderContentMatch] = [:]
        FolderContentChecker(self) { update, _ in
            lock.lock()
            results.merge(update) { $1 }
            lock.unlock()
        }.run()
        apply(results)
    }
}
