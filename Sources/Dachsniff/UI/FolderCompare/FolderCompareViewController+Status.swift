import AppKit
import DachsniffCore

// MARK: - 상태 문구

extension FolderCompareViewController {
    var canCompare: Bool { folders.left != nil && folders.right != nil }

    var statusText: String {
        if case .comparing(let progress) = session.state { return FolderCompareText.progress(progress) }
        guard let comparison = session.comparison else { return "" }
        // 내용을 읽는 데 몇 시간이 걸릴 수 있어, 폴더가 바뀌었다는 안내보다 진행 상황을 먼저 보인다.
        if let checking = session.checking {
            return FolderCompareText.progress(
                checking, isFull: comparison.contentCheck != nil, remainingSeconds: session.remainingSeconds)
        }
        if let side = session.disconnectedSide { return FolderCompareText.failure(.disconnected(side)) }
        guard let notice = isOutdated ? "폴더 내용이 바뀌었습니다. 다시 비교하세요." : message else {
            return FolderCompareText.summary(comparison)
        }
        return [FolderCompareText.contentGaps(comparison), notice].compactMap { $0 }.joined(separator: " ")
    }

    /// 읽지 못한 것의 목록(풀이말).
    var statusDetails: String? {
        guard let comparison = session.comparison else { return nil }
        let parts = [
            FolderCompareText.unreadList(comparison).map { "읽지 못한 폴더\n\($0)" },
            FolderCompareText.unreadContentsList(comparison).map { "내용을 읽지 못한 항목\n\($0)" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    var emptyText: String {
        switch session.state {
        case .waiting: return "비교할 폴더를 양쪽에 선택하세요."
        case .comparing: return ""
        case .stopped: return "비교를 중단했습니다."
        case .failed(let failure): return FolderCompareText.failure(failure)
        case .compared:
            guard let comparison = session.comparison, comparison.rows.isEmpty else {
                return nameMatcher.isPending ? "" : "해당하는 항목이 없습니다."
            }
            return FolderCompareText.noDifferences(comparison)
        }
    }
}

// MARK: - 비교한 폴더가 바뀌었는지

extension FolderCompareViewController {
    /// 다른 작업(다른 창, 실행 취소)이 비교한 폴더 안을 바꾸면 다시 비교하라고 알린다.
    /// 비교하는 동안의 변경도 이미 읽은 폴더의 것일 수 있어 똑같이 알린다.
    func foldersDidChange(_ keys: Set<String>) {
        if skipsNextChange {
            skipsNextChange = false
        } else if session.folderKeys != nil {
            noteChanges(in: keys)
        } else if session.isRunning {
            earlyChanges.formUnion(keys)
        }
    }

    func noteChanges(in keys: Set<String>) {
        guard let roots = session.folderKeys, !isOutdated,
              keys.contains(where: { Self.isInside($0, roots.left) || Self.isInside($0, roots.right) }) else { return }
        isOutdated = true
        updateControls()
    }

    /// 다른 앱이 바꾼 것. 이 창에서 복사한 자리는 뺀다.
    func noteOutsideChanges(_ paths: [String], on side: FolderCompareSide) {
        guard !isOutdated, paths.contains(where: { !isCopied($0, on: side) }) else { return }
        isOutdated = true
        updateControls()
    }

    private func isCopied(_ path: String, on side: FolderCompareSide) -> Bool {
        var path = path
        while !copiedPaths[side].contains(path) {
            guard let slash = path.lastIndex(of: "/") else { return false }
            path = String(path[..<slash])
        }
        return true
    }
}
