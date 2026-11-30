import Foundation

/// 분할 방향.
///
/// `NSSplitView`와의 대응: `.sideBySide`는 `isVertical = true`(세로 구분선),
/// `.stacked`는 `isVertical = false`(가로 구분선).
public enum SplitAxis: String, Codable, Equatable, Sendable {
    /// 칸을 왼쪽에서 오른쪽으로 놓는다.
    case sideBySide
    /// 칸을 위에서 아래로 쌓는다.
    case stacked
}

/// 새 칸을 기존 칸의 앞(왼쪽·위)과 뒤(오른쪽·아래) 중 어디에 둘지.
public enum PanePlacement: Equatable, Sendable {
    case before
    case after
}

/// 칸 안의 탭 하나. 현재 폴더만 기억한다. 이동 이력은 저장하지 않는다.
public struct PaneTab: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// 탭이 보여 주는 폴더. 바꿀 때는 `PaneLayout.updateTabURL(_:to:)`를 쓴다.
    public internal(set) var url: URL

    public init(id: UUID = UUID(), url: URL) {
        self.id = id
        self.url = url
    }
}

extension PaneTab: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, url
    }

    /// id가 없거나 깨졌으면 새로 만든다. URL이 파일 URL이 아니면 거부한다(상위에서 이 탭만 버린다).
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let string = try container.decode(String.self, forKey: .url)
        guard let url = URL(string: string), url.isFileURL, !url.path.isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .url, in: container, debugDescription: "파일 URL이 아닙니다: \(string)"
            )
        }
        let id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? nil
        self.init(id: id ?? UUID(), url: url)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(url.absoluteString, forKey: .url)
    }
}
