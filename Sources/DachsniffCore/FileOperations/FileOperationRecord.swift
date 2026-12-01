import Foundation

/// 작업이 실제로 디스크에 남긴 변화 하나. 실행 취소는 이것을 거꾸로 실행한다.
/// 각 효과의 역은 다시 효과가 되므로, 실행 취소의 기록으로 실행 복귀를 할 수 있다.
public enum FileEffect: Equatable {
    /// 새로 생긴 항목(복사본, 새 폴더, 가상본, 압축 파일). 역: 휴지통으로 이동.
    case created(URL)
    /// 옮기거나 이름을 바꿈. 역: 되돌려 옮김.
    case moved(from: URL, to: URL)
    /// 휴지통으로 감(사용자가 휴지통으로 보냈거나 대치되어 밀려남). 역: 원래 자리로 되돌림.
    case trashed(original: URL, trashURL: URL)
    /// 휴지통에서 되돌림. 역: 다시 휴지통으로.
    case restored(original: URL, fromTrash: URL)
    /// 병합 이동 뒤 비어서 지운 원본 폴더. 역: 빈 폴더를 다시 만든다.
    case removedEmptyFolder(URL)
    /// 실행 취소로 다시 만든 빈 폴더. 역: 비어 있으면 지운다.
    case createdEmptyFolder(URL)
    /// 휴지통이 없는 볼륨에서 대치되어 영구 삭제됨. 되돌릴 수 없다.
    case deletedPermanently(URL)

    /// 효과 뒤에 그 자리에 남아 있는 항목. 되돌린 뒤 UI가 선택할 항목을 고르는 데 쓴다.
    var resultingURL: URL? {
        switch self {
        case .created(let url), .createdEmptyFolder(let url): return url
        case .moved(_, let to): return to
        case .restored(let original, _): return original
        case .trashed, .removedEmptyFolder, .deletedPermanently: return nil
        }
    }

    /// 경로로 비교한다. 같은 폴더라도 만든 시점에 따라 URL 끝의 "/"가 다를 수 있기 때문이다.
    public static func == (lhs: FileEffect, rhs: FileEffect) -> Bool {
        lhs.comparisonKey == rhs.comparisonKey
    }

    /// 경로로 만든 비교 키. 실행 취소의 항목 확인(`FileIdentityLedger`)에도 쓴다.
    var comparisonKey: [String] {
        func key(_ url: URL) -> String { url.standardizedFileURL.path }
        switch self {
        case .created(let url): return ["created", key(url)]
        case .moved(let from, let to): return ["moved", key(from), key(to)]
        case .trashed(let original, let trashURL): return ["trashed", key(original), key(trashURL)]
        case .restored(let original, let trashURL): return ["restored", key(original), key(trashURL)]
        case .removedEmptyFolder(let url): return ["removedEmptyFolder", key(url)]
        case .createdEmptyFolder(let url): return ["createdEmptyFolder", key(url)]
        case .deletedPermanently(let url): return ["deletedPermanently", key(url)]
        }
    }

    var primaryURL: URL {
        switch self {
        case .created(let url), .removedEmptyFolder(let url), .createdEmptyFolder(let url),
             .deletedPermanently(let url):
            return url
        case .moved(let from, _): return from
        case .trashed(let original, _), .restored(let original, _): return original
        }
    }
}

/// 끝난(또는 중간에 멈춘) 작업 하나의 실행 취소 정보. 실제로 일어난 효과만 담는다.
public struct FileOperationRecord: Equatable {
    public let kind: FileOperationKind
    /// 일어난 순서. 되돌릴 때는 뒤에서부터 되돌린다.
    public let effects: [FileEffect]

    public init(kind: FileOperationKind, effects: [FileEffect]) {
        self.kind = kind
        self.effects = effects
    }

    /// 되돌릴 효과가 하나라도 있는지. 없으면 실행 취소 목록에 넣지 않는다.
    public var isUndoable: Bool {
        effects.contains { if case .deletedPermanently = $0 { return false } else { return true } }
    }

    /// 실행 취소 메뉴 이름. 예: "이동 실행 취소".
    public var undoActionName: String { "\(kind.actionName) 실행 취소" }
    /// 실행 복귀 메뉴 이름. 예: "이동 실행 복귀".
    public var redoActionName: String { "\(kind.actionName) 실행 복귀" }
}
