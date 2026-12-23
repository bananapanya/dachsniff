import Foundation

/// 큐에 넣는 작업 하나. 여러 항목을 받는 작업은 항목별로 진행하고, 한 항목이 실패해도 나머지를 계속한다.
public enum FileOperation: Equatable {
    /// `destination` 폴더 안으로 복사. 원본이 이미 그 폴더에 있으면 Finder처럼 "복사본"을 만든다.
    case copy([URL], to: URL)
    /// 항목마다 정해 둔 자리로 복사(폴더 비교). 한 번에 실행 취소한다.
    case copyEach([PlannedCopy])
    /// `destination` 폴더 안으로 이동. 같은 볼륨이면 이름 바꾸기, 다른 볼륨이면 복사 후 원본 삭제.
    /// 원본이 이미 그 폴더에 있으면 아무것도 하지 않는다.
    case move([URL], to: URL)
    /// 같은 폴더에 "이름 복사본"을 만든다.
    case duplicate([URL])
    /// 같은 폴더 안에서 이름만 바꾼다. 이름은 `RenameValidator`로 다시 검사한다.
    case rename(URL, to: String)
    case batchRename([RenameChange])
    case group([URL], in: URL, name: String)
    case newFile(in: URL, name: String, template: URL?)
    case extract(URL, into: URL, newFolder: Bool)
    case deleteTrash([TrashEntry])
    /// 폴더 안에 새 폴더. 이름이 없으면 "무제 폴더", "무제 폴더 2", …
    case newFolder(in: URL, name: String?)
    /// Finder 가상본(북마크 데이터를 담은 별칭 파일). 폴더가 없으면 각 원본 옆에 만든다.
    case makeAlias([URL], in: URL?)
    /// Finder와 같은 zip. 항목 하나면 "이름.zip", 여럿이면 "아카이브.zip"을 첫 항목의 폴더에 만든다.
    case compress([URL])
    case moveToTrash([URL])
    /// 휴지통에 있는 항목을 원래 자리로 되돌린다.
    case restoreFromTrash([TrashedItem])
    /// 실행 취소·복귀. 기록의 효과를 거꾸로 되돌린다. 보통은 `FileOperationQueue.undo()`가 만든다.
    case revert(FileOperationRecord)

    var isTransfer: Bool {
        switch self {
        case .copy, .copyEach, .move, .duplicate: return true
        default: return false
        }
    }

    var revertRecord: FileOperationRecord? {
        if case .revert(let record) = self { return record }
        return nil
    }

    public var kind: FileOperationKind {
        switch self {
        case .copy, .copyEach: return .copy
        case .move: return .move
        case .duplicate: return .duplicate
        case .rename, .batchRename: return .rename
        case .group: return .group
        case .newFile: return .newFile
        case .extract: return .extract
        case .deleteTrash: return .deleteTrash
        case .newFolder: return .newFolder
        case .makeAlias: return .makeAlias
        case .compress: return .compress
        case .moveToTrash: return .moveToTrash
        case .restoreFromTrash: return .restoreFromTrash
        case .revert(let record): return record.kind
        }
    }

    /// 작업이 다루는 원본 항목. 진행률 창의 제목에 쓴다.
    public var sourceURLs: [URL] {
        switch self {
        case .copy(let urls, _), .move(let urls, _), .duplicate(let urls), .makeAlias(let urls, _),
             .compress(let urls), .moveToTrash(let urls):
            return urls
        case .copyEach(let copies): return copies.map(\.source)
        case .rename(let url, _), .extract(let url, _, _): return [url]
        case .batchRename(let changes): return changes.map(\.url)
        case .group(let urls, _, _): return urls
        case .newFile(let folder, _, let template): return [template ?? folder]
        case .deleteTrash(let entries): return entries.map(\.url)
        case .newFolder(let folder, _): return [folder]
        case .restoreFromTrash(let items): return items.map(\.originalURL)
        case .revert(let record): return record.effects.map(\.primaryURL)
        }
    }

    /// 진행률 창 제목. 예: "“a.txt” 복사 중", "3개 항목 복사 중", "“이동” 실행 취소 중".
    public var progressTitle: String {
        if case .revert(let record) = self {
            return "\(record.kind.actionName) 되돌리는 중"
        }
        let urls = sourceURLs
        let subject = urls.count == 1 ? "“\(urls[0].lastPathComponent)”" : "\(BrowserStatusText.count(urls.count))개 항목"
        return "\(subject) \(kind.progressVerb)"
    }

    /// 붙여넣기(⌘V)·드롭을 작업으로 바꾼다.
    public static func transfer(_ urls: [URL], into folder: URL, intent: TransferIntent) -> FileOperation {
        switch intent {
        case .copy: return .copy(urls, to: folder)
        case .move: return .move(urls, to: folder)
        }
    }
}

public enum FileOperationKind: Equatable {
    case group, newFile, extract, deleteTrash
    case copy, move, duplicate, rename, newFolder, makeAlias, compress, moveToTrash, restoreFromTrash

    /// 편집 메뉴의 실행 취소 이름. "이동 실행 취소"처럼 쓴다.
    public var actionName: String {
        switch self {
        case .group: return "선택 항목으로 폴더 만들기"
        case .newFile: return "새 파일"
        case .extract: return "압축 풀기"
        case .deleteTrash: return "영구 삭제"
        case .copy: return "복사"
        case .move: return "이동"
        case .duplicate: return "복제"
        case .rename: return "이름 변경"
        case .newFolder: return "새 폴더"
        case .makeAlias: return "가상본 만들기"
        case .compress: return "압축"
        case .moveToTrash: return "휴지통으로 이동"
        case .restoreFromTrash: return "되돌려 놓기"
        }
    }

    var progressVerb: String {
        switch self {
        case .group: return "폴더로 묶는 중"
        case .newFile: return "파일 만드는 중"
        case .extract: return "압축 푸는 중"
        case .deleteTrash: return "영구 삭제 중"
        case .copy: return "복사 중"
        case .move: return "이동 중"
        case .duplicate: return "복제 중"
        case .rename: return "이름 변경 중"
        case .newFolder: return "폴더 만드는 중"
        case .makeAlias: return "가상본 만드는 중"
        case .compress: return "압축 중"
        case .moveToTrash: return "휴지통으로 이동 중"
        case .restoreFromTrash: return "되돌려 놓는 중"
        }
    }
}

/// 휴지통에 있는 항목과 원래 자리.
public struct TrashedItem: Equatable {
    let entry: TrashEntry?
    public let trashURL: URL
    public let originalURL: URL

    public init(entry: TrashEntry, destination: URL) {
        self.entry = entry
        trashURL = entry.url
        originalURL = destination
    }

    public init(trashURL: URL, originalURL: URL) {
        entry = nil
        self.trashURL = trashURL
        self.originalURL = originalURL
    }
}
