import Foundation

// MARK: - 작업이 바꾼 폴더
//
// 실시간 갱신(FSEvents, 5단계)이 생기기 전까지는 작업이 끝날 때 이 폴더들을 보여 주는 목록을 다시 읽는다.
// 일부만 끝났거나 실패·취소된 작업도 시도한 폴더를 모두 담는다(어디까지 바뀌었는지 모르므로).

/// 같은 폴더인지 견주는 키. 심볼릭 링크(`/tmp` → `/private/tmp`)와 끝의 "/"를 정리한 경로다. 디스크를 읽는다.
public enum FolderKey {
    public static func of(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}

extension FileOperation {
    /// 작업이 내용을 바꿀 수 있는 폴더. 원본의 상위 폴더와 대상 폴더.
    public var affectedFolders: [URL] {
        switch self {
        case .copy(let urls, let folder), .move(let urls, let folder):
            return parents(of: urls) + [folder]
        case .copyEach(let copies):
            return parents(of: copies.map(\.destination))
        case .duplicate(let urls), .compress(let urls), .moveToTrash(let urls):
            return parents(of: urls)
        case .makeAlias(let urls, let folder):
            return folder.map { [$0] } ?? parents(of: urls)
        case .rename(let url, _):
            return parents(of: [url])
        case .batchRename, .deleteTrash:
            return parents(of: sourceURLs)
        case .group(_, let folder, let name):
            return [folder, folder.appendingPathComponent(name, isDirectory: true)]
        case .newFile(let folder, _, _), .extract(_, let folder, _), .newFolder(let folder, _):
            return [folder]
        case .restoreFromTrash(let items):
            return parents(of: items.map(\.originalURL)) + parents(of: items.map(\.trashURL))
        case .revert(let record):
            return record.affectedFolders
        }
    }

    private func parents(of urls: [URL]) -> [URL] { uniqueParentFolders(of: urls) }
}

/// 항목들이 든 폴더. 처음 나온 순서로 하나씩만. 수만 개를 옮겨도 폴더는 몇 개뿐이므로 경로 문자열로 먼저 거른다.
func uniqueParentFolders(of urls: [URL]) -> [URL] {
    var seen: Set<String> = []
    return urls.compactMap { url in
        guard let parent = CanonicalPath.parent(of: url.path), seen.insert(parent).inserted else { return nil }
        return URL(fileURLWithPath: parent, isDirectory: true)
    }
}

extension FileOperationRecord {
    /// 실제로 일어난 효과가 바꾼 폴더.
    public var affectedFolders: [URL] { uniqueParentFolders(of: effects.flatMap(\.touchedItems)) }
}

extension FileEffect {
    /// 이 효과로 생기거나 사라진 자리.
    var touchedItems: [URL] {
        switch self {
        case .created(let url), .removedEmptyFolder(let url), .createdEmptyFolder(let url), .deletedPermanently(let url):
            return [url]
        case .moved(let from, let to): return [from, to]
        case .trashed(let original, let trashURL), .restored(let original, let trashURL): return [original, trashURL]
        }
    }
}

extension FileOperationResult {
    /// 다시 읽어야 할 폴더(작업과 실제 효과를 합쳐 겹치지 않게). 순서는 처음 나온 순서.
    public var affectedFolders: [URL] {
        var seen: Set<String> = []
        return (operation.affectedFolders + record.affectedFolders).filter { url in
            seen.insert(url.standardizedFileURL.path).inserted
        }
    }

    /// 실패를 사용자에게 알릴 요약. 실패가 없으면 nil.
    public var failureSummary: FileOperationFailureSummary? {
        FileOperationFailureSummary(result: self)
    }
}

// MARK: - 실패 요약

/// 작업 실패 알림에 쓸 문구. 메시지는 엔진의 한국어 문구를 그대로 쓴다.
public struct FileOperationFailureSummary: Equatable {
    /// 알림 제목. 실패가 하나면 그 메시지, 여럿이면 몇 개가 실패했는지.
    public let title: String
    /// 본문에 보일 메시지(최대 `maximumDetails`개, 같은 문구는 한 번만).
    public let details: [String]
    /// 본문에 다 싣지 못한 메시지 수.
    public let hiddenCount: Int

    public init?(result: FileOperationResult, maximumDetails: Int = 5) {
        let failures = result.failures
        guard !failures.isEmpty else { return nil }
        let action = result.operation.kind.actionName
        let isRevert: Bool
        if case .revert = result.operation { isRevert = true } else { isRevert = false }

        var seen: Set<String> = []
        let messages = failures.map(\.message).filter { seen.insert($0).inserted }

        if failures.count == 1 {
            title = messages[0]
            details = []
            hiddenCount = 0
            return
        }
        let subject = isRevert ? "“\(action)” 작업을 되돌리는 중에" : "“\(action)” 작업에서"
        title = "\(subject) 항목 \(failures.count)개를 처리하지 못했습니다."
        details = Array(messages.prefix(max(0, maximumDetails)))
        hiddenCount = messages.count - details.count
    }

    /// 알림 본문. 메시지를 줄마다 하나씩 적고, 남은 수를 덧붙인다.
    public var informativeText: String {
        var lines = details
        if hiddenCount > 0 {
            lines.append("이 밖에 다른 오류가 \(hiddenCount)개 더 있습니다.")
        }
        return lines.joined(separator: "\n")
    }
}
