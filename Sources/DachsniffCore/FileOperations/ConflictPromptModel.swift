import Foundation

/// 충돌 대화상자에 보여 줄 값. `FileConflict`는 실제 파일에서만 만들 수 있어, 화면은 이 평범한 값으로 그린다.
public struct ConflictPromptModel: Equatable {
    public struct Item: Equatable {
        public let url: URL
        public let isDirectory: Bool
        /// 파일이면 크기, 폴더면 nil.
        public let size: Int64?
        public let modified: Date?

        public init(url: URL, isDirectory: Bool, size: Int64?, modified: Date?) {
            self.url = url
            self.isDirectory = isDirectory
            self.size = size
            self.modified = modified
        }
    }

    public enum Side: Equatable {
        case source, existing
    }

    public let kind: FileOperationKind
    public let source: Item
    public let existing: Item
    public let canMerge: Bool
    public let canReplace: Bool

    public init(kind: FileOperationKind, source: Item, existing: Item, canMerge: Bool, canReplace: Bool) {
        self.kind = kind
        self.source = source
        self.existing = existing
        self.canMerge = canMerge
        self.canReplace = canReplace
    }

    public init(_ conflict: FileConflict) {
        self.init(
            kind: conflict.kind,
            source: Item(
                url: conflict.source, isDirectory: conflict.sourceIsDirectory,
                size: conflict.sourceSize, modified: conflict.sourceModified
            ),
            existing: Item(
                url: conflict.existing, isDirectory: conflict.existingIsDirectory,
                size: conflict.existingSize, modified: conflict.existingModified
            ),
            canMerge: conflict.canMerge,
            canReplace: conflict.canReplace
        )
    }

    // MARK: - 문구

    public var itemName: String { existing.url.lastPathComponent }

    /// 충돌이 난 대상 폴더(기존 항목이 든 폴더).
    public var destinationFolderName: String { existing.url.deletingLastPathComponent().lastPathComponent }

    public var message: String {
        "“\(itemName)” 항목이 “\(destinationFolderName)” 폴더에 이미 있습니다."
    }

    public var informativeText: String {
        var lines: [String] = []
        if canMerge {
            lines.append("병합하면 두 폴더의 내용이 하나로 합쳐지고, 안에서 또 겹치는 항목은 다시 묻습니다.")
        }
        if canReplace {
            let target = existing.isDirectory ? "폴더" : "항목"
            lines.append("대치하면 기존 \(target)를 휴지통으로 옮깁니다. 휴지통을 사용할 수 없으면 영구 삭제 전에 다시 묻습니다.")
        } else {
            lines.append("기존 항목이 원본을 포함하고 있어 대치할 수 없습니다.")
        }
        lines.append("둘 다 유지하면 새 항목에 다른 이름이 붙습니다.")
        return lines.joined(separator: " ")
    }

    // MARK: - 선택지

    /// 이 충돌에서 고를 수 있는 동작. 첫 번째가 기본 버튼(아무것도 잃지 않는 "둘 다 유지")이고 마지막은 "중단"이다.
    public var availableActions: [ConflictAction] {
        var actions: [ConflictAction] = [.keepBoth, .skip]
        if canMerge { actions.append(.merge) }
        if canReplace { actions.append(.replace) }
        actions.append(.stop)
        return actions
    }

    public static func buttonTitle(for action: ConflictAction) -> String {
        switch action {
        case .replace: return "대치"
        case .skip: return "건너뛰기"
        case .keepBoth: return "둘 다 유지"
        case .merge: return "병합"
        case .stop: return "중단"
        }
    }

    public static let applyToAllTitle = "나머지 항목에 모두 적용"

    // MARK: - 비교

    /// 수정일이 더 늦은 쪽. 모르거나 1초 안팎으로 같으면 nil.
    public var newerSide: Side? {
        guard let a = source.modified, let b = existing.modified, abs(a.timeIntervalSince(b)) >= 1 else { return nil }
        return a > b ? .source : .existing
    }

    /// 크기가 더 큰 쪽. 폴더가 끼었거나 같으면 nil(폴더는 크기를 세지 않았다).
    public var largerSide: Side? {
        guard let a = source.size, let b = existing.size, a != b else { return nil }
        return a > b ? .source : .existing
    }
}
