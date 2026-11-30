import Foundation
@testable import FinderPlusCore

/// 테스트용 임시 폴더. 실제 경로(`/private/var/...`)로 정리해 둔다. 해제할 때 권한을 되돌리고 지운다.
final class TemporaryTree {
    let root: URL
    let path: String

    init(_ label: String = "index") throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        path = CanonicalPath.resolve(base.path)
        root = URL(fileURLWithPath: path, isDirectory: true)
    }

    deinit {
        // chmod 000 한 폴더도 지울 수 있게 되돌린다.
        if let enumerator = FileManager.default.enumerator(atPath: path) {
            chmod(path, 0o755)
            while let relative = enumerator.nextObject() as? String {
                chmod(path + "/" + relative, 0o755)
            }
        }
        try? FileManager.default.removeItem(at: root)
    }

    func url(_ relative: String) -> URL {
        root.appendingPathComponent(relative)
    }

    func fullPath(_ relative: String) -> String {
        path + "/" + relative
    }

    func makeDirectory(_ relative: String) throws {
        try FileManager.default.createDirectory(at: url(relative), withIntermediateDirectories: true)
    }

    func makeFile(_ relative: String, bytes: Int = 0) throws {
        let fileURL = url(relative)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(repeating: 0x61, count: bytes).write(to: fileURL)
    }

    func remove(_ relative: String) throws {
        try FileManager.default.removeItem(at: url(relative))
    }

    func move(_ from: String, _ to: String) throws {
        try FileManager.default.moveItem(at: url(from), to: url(to))
    }
}

/// 조건이 참이 될 때까지 기다린다. FSEvents 테스트가 느린 기계에서도 흔들리지 않도록 넉넉히 잡는다.
func eventually(timeout: TimeInterval = 15, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 50_000_000)
    }
    return condition()
}

/// 디스크 없이 인덱스를 채운다. `paths`는 루트 기준 상대 경로이고 `/`로 끝나면 폴더다.
@discardableResult
func makeIndex(root: String = "/r", _ paths: [String], size: Int64 = 0) -> FileIndex {
    let index = FileIndex()
    let rootID = index.addRoot(path: root)
    var ids: [String: FileIndex.EntryID] = ["": rootID]
    for raw in paths {
        let isDirectory = raw.hasSuffix("/")
        let relative = isDirectory ? String(raw.dropLast()) : raw
        let components = relative.split(separator: "/").map(String.init)
        var parentKey = ""
        for (position, component) in components.enumerated() {
            let key = parentKey.isEmpty ? component : parentKey + "/" + component
            let last = position == components.count - 1
            if ids[key] == nil {
                ids[key] = index.insert(
                    name: component, under: ids[parentKey]!, isDirectory: !last || isDirectory, size: last ? size : 0
                )
            }
            parentKey = key
        }
    }
    return index
}

extension FileIndex {
    /// 검색 결과 경로만.
    func paths(_ text: String, configure: (inout SearchQuery) -> Void = { _ in }) throws -> [String] {
        var query = SearchQuery(text: text, limit: 1000)
        configure(&query)
        return try search(query).hits.map(\.path)
    }

    /// 루트 아래 모든 경로(정렬).
    func allPaths() throws -> [String] {
        try search(SearchQuery(text: "", limit: Int.max / 2)).hits.map(\.path).sorted()
    }
}
