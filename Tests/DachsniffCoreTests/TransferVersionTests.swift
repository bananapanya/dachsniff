import Foundation
import Testing
@testable import DachsniffCore

/// 다른 디스크로 옮길 때 원본을 지워도 되는지 가르는 목록이라, 빠진 항목이 있으면 안 된다.
@Suite struct TransferVersionTests {
    private func withTree(_ count: Int, _ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-\(UUID().uuidString)", isDirectory: true)
        let nested = root.appendingPathComponent("안쪽/더 안쪽", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for number in 0..<count { try Data().write(to: nested.appendingPathComponent("파일 \(number)")) }
        try body(root)
    }

    /// 묶음(128개)의 경계 앞뒤에서도 모두 담는다.
    @Test(arguments: [0, 125, 126, 127, 300]) func listsEveryItem(_ count: Int) throws {
        try withTree(count) { root in
            var checks = 0
            let tree = TransferVersion.tree(root) { checks += 1 }
            #expect(tree.count == count + 3)
            #expect(checks == count + 2)
            let expected = try FileManager.default.subpathsOfDirectory(atPath: root.path) + [""]
            #expect(Set(tree.keys) == Set(expected))
        }
    }

    @Test func cancellationStopsTheListing() throws {
        try withTree(300) { root in
            var checks = 0
            #expect(throws: CancellationError.self) {
                try TransferVersion.tree(root) {
                    checks += 1
                    if checks == 200 { throw CancellationError() }
                }
            }
            #expect(checks == 200)
        }
    }
}
