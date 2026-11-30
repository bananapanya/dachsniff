import Foundation

// 저장 형식 (JSON):
//   레이아웃: { "version": 1, "activePaneID": UUID, "root": 노드 }
//   칸:       { "kind": "pane", "id": UUID, "tabs": [{ "id": UUID, "url": "file:///..." }], "selectedIndex": 0 }
//   분할:     { "kind": "split", "id": UUID, "axis": "sideBySide" | "stacked", "children": [노드], "fractions": [0.5, 0.5] }
//
// 디코딩은 고칠 수 있는 것은 고치고, 고칠 수 없는 것만 버린다.
// - 깨진 탭·자식 노드는 그것만 버린다. 탭이 남지 않은 칸, 자식이 남지 않은 분할도 버린다.
// - 비율 개수가 자식 수와 다르면 균등하게, 합이 1이 아니면 맞춘다(`PaneLayout.init?(root:activePaneID:)`).
// - 선택 인덱스가 범위 밖이면 범위 안으로, 활성 칸이 없으면 첫 칸으로 맞춘다.
// - 버전이 없거나 지원하지 않는 버전, 남는 칸이 없는 경우만 오류를 던진다.

extension PaneLayout: Codable {
    /// 현재 저장 형식 버전. 형식을 바꾸면 올리고 이전 버전 읽기를 유지한다.
    public static let formatVersion = 1

    private enum CodingKeys: String, CodingKey {
        case version, activePaneID, root
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard (1...Self.formatVersion).contains(version) else {
            throw DecodingError.dataCorruptedError(
                forKey: .version, in: container, debugDescription: "지원하지 않는 레이아웃 형식 버전: \(version)"
            )
        }
        let root = try container.decode(PaneNode.self, forKey: .root)
        let activePaneID = (try? container.decodeIfPresent(UUID.self, forKey: .activePaneID)) ?? nil
        guard let layout = PaneLayout(root: root, activePaneID: activePaneID) else {
            throw DecodingError.dataCorruptedError(
                forKey: .root, in: container, debugDescription: "레이아웃에 칸이 없습니다."
            )
        }
        self = layout
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.formatVersion, forKey: .version)
        try container.encode(activePaneID, forKey: .activePaneID)
        try container.encode(root, forKey: .root)
    }
}

extension PaneNode: Codable {
    private enum Kind: String, Codable {
        case pane, split
    }

    private enum CodingKeys: String, CodingKey {
        case kind, id, tabs, selectedIndex, axis, children, fractions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? nil

        switch try container.decode(Kind.self, forKey: .kind) {
        case .pane:
            let tabs = try container.decode([LossyDecodable<PaneTab>].self, forKey: .tabs).compactMap(\.value)
            let selectedIndex = (try? container.decodeIfPresent(Int.self, forKey: .selectedIndex)) ?? nil
            guard let pane = Pane(id: id ?? UUID(), tabs: tabs, selectedIndex: selectedIndex ?? 0) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .tabs, in: container, debugDescription: "탭이 없는 칸입니다."
                )
            }
            self = .pane(pane)

        case .split:
            let axis = try container.decode(SplitAxis.self, forKey: .axis)
            let decoded = try container.decode([LossyDecodable<PaneNode>].self, forKey: .children)
            let rawFractions = (try? container.decodeIfPresent([Double].self, forKey: .fractions)) ?? nil

            // 버린 자식의 비율도 함께 버린다. 개수가 처음부터 맞지 않으면 비율을 믿지 않는다.
            var children: [PaneNode] = []
            var fractions: [Double] = []
            let aligned = rawFractions?.count == decoded.count
            for (index, child) in decoded.enumerated() {
                guard let node = child.value else { continue }
                children.append(node)
                if aligned, let rawFractions { fractions.append(rawFractions[index]) }
            }

            switch children.count {
            case 0:
                throw DecodingError.dataCorruptedError(
                    forKey: .children, in: container, debugDescription: "자식이 없는 분할입니다."
                )
            case 1:
                self = children[0]
            default:
                self = .split(PaneSplit(
                    id: id ?? UUID(), axis: axis, children: children, fractions: aligned ? fractions : nil
                ))
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        switch self {
        case .pane(let pane):
            try container.encode(Kind.pane, forKey: .kind)
            try container.encode(pane.tabs, forKey: .tabs)
            try container.encode(pane.selectedIndex, forKey: .selectedIndex)
        case .split(let split):
            try container.encode(Kind.split, forKey: .kind)
            try container.encode(split.axis, forKey: .axis)
            try container.encode(split.children, forKey: .children)
            try container.encode(split.fractions, forKey: .fractions)
        }
    }
}

/// 배열의 원소 하나가 깨져도 배열 전체를 버리지 않게 한다.
struct LossyDecodable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}
