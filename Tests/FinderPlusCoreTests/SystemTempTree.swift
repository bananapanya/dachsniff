import Foundation
@testable import FinderPlusCore

/// 시스템 연동 테스트용 임시 폴더. 해제될 때 잠금·권한을 풀고 지운다.
final class SystemTempTree {
    /// `/var` → `/private/var` 링크를 풀어 경로 비교가 어긋나지 않게 한다.
    let root: URL

    init() throws {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        root = base.appendingPathComponent("finderplus-sys-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        Self.restoreAccess(root)
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func file(_ name: String, bytes: Int = 0) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    @discardableResult
    func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 이 임시 볼륨에서 확장 속성을 쓸 수 있는지. 못 쓰면 태그·코멘트 테스트는 건너뛴다.
    func supportsExtendedAttributes() -> Bool {
        guard let probe = try? file(".xattr-probe") else { return false }
        defer { try? FileManager.default.removeItem(at: probe) }
        return (try? ExtendedAttributes.write(Data([1]), name: "com.finderplus.probe", at: probe)) != nil
    }

    /// 테스트가 걸어 둔 잠금·접근 금지를 풀어 삭제가 가능하게 한다.
    private static func restoreAccess(_ directory: URL) {
        let fileManager = FileManager.default
        try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        guard let children = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return }
        for child in children {
            var url = directory.appendingPathComponent(child)
            var values = URLResourceValues()
            values.isUserImmutable = false
            try? url.setResourceValues(values)
            if (try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]))?.isDirectory == true {
                restoreAccess(url)
            }
        }
    }
}
