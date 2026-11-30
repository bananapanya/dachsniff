import Foundation

/// 창 배치(`WorkspaceState`)를 JSON 파일 하나에 저장하고 읽는다. 저장 위치는 주입받는다.
public struct PaneLayoutStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// 파일이 없거나, 읽을 수 없거나, 형식이 깨졌으면 nil. 오류를 던지지 않는다.
    /// 고칠 수 있는 손상은 디코딩 중에 고친다(`PaneLayout+Codable.swift` 참고).
    public func load() -> WorkspaceState? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(WorkspaceState.self, from: data)
    }

    /// 부모 폴더가 없으면 만들고, 원자적으로 덮어쓴다. 실패하면 파일 시스템 오류를 던진다.
    public func save(_ state: WorkspaceState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }
}
