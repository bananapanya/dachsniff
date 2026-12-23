import Foundation

/// 폴더 비교 창의 문구.
public enum FolderCompareText {
    public static func name(of side: FolderCompareSide) -> String {
        side == .left ? "왼쪽" : "오른쪽"
    }

    public static func status(of row: FolderCompareRow) -> String {
        switch row.status {
        case .only(let side): return "\(name(of: side))에만 있음" + (row.items[side].flatMap(contents) ?? "")
        case .contentsDiffer: return row.newerSide.map { "다름 · \(name(of: $0))이 최신" } ?? (row.mayBeDamaged ? "내용만 다름" : "내용이 다름")
        case .datesDiffer: return "날짜만 다름"
        case .kindsDiffer: return "종류가 다름"
        }
    }

    /// 차이만으로는 무엇을 해야 할지 알기 어려운 줄의 풀이말.
    public static func statusHelp(of row: FolderCompareRow) -> String? {
        guard row.mayBeDamaged else { return nil }
        return "크기와 수정일이 같은데 내용이 다른 파일입니다. 한쪽이 손상됐을 수 있으니 양쪽을 열어 확인한 뒤 온전한 쪽에서 복사하세요."
    }

    /// 한 줄로 합친 폴더에 든 파일 수.
    private static func contents(of item: SeenItem) -> String? {
        item.kind == .folder && item.fileCount > 0 ? " · 파일 \(count(item.fileCount))개" : nil
    }

    public static func filter(_ filter: FolderCompareFilter, count: Int) -> String {
        let name: String
        switch filter {
        case .all: name = "전체"
        case .onlyLeft: name = "왼쪽에만"
        case .onlyRight: name = "오른쪽에만"
        case .different: name = "다름"
        }
        return "\(name) \(self.count(count))"
    }

    // MARK: - 상태 줄

    public static func progress(_ progress: FolderComparer.Progress) -> String {
        "비교하는 중… 항목 \(count(progress.examinedCount))개"
    }

    /// - Parameters:
    ///   - isFull: 날짜가 같은 파일까지 모두 읽는 중인지.
    ///   - remainingSeconds: 남은 시간. 아직 모르면 nil.
    public static func progress(
        _ progress: FolderContentChecker.Progress, isFull: Bool, remainingSeconds: TimeInterval? = nil
    ) -> String {
        let bytes = "\(BrowserStatusText.bytes(progress.totalBytes)) 중 \(BrowserStatusText.bytes(progress.checkedBytes))"
        let remaining = remainingSeconds.map { " · " + OperationProgressFormatter.remainingText($0) } ?? ""
        return "\(isFull ? "파일 내용을 비교하는 중" : "날짜만 다른 항목의 내용을 확인하는 중")… \(count(progress.checkedCount))/\(count(progress.totalCount)) · \(bytes)\(remaining)"
    }

    /// 비교가 끝난 뒤의 한 줄. 비교하지 못한 것이 있으면 함께 알린다.
    public static func summary(_ comparison: FolderComparison) -> String {
        let isFull = comparison.contentCheck.map { $0.checkedCount >= $0.totalCount } ?? false
        var parts = ["양쪽에서 항목 \(count(comparison.examinedCount))개를 \(isFull ? "내용까지 " : "")비교했습니다."]
        if let gaps = contentGaps(comparison) { parts.append(gaps) }
        if comparison.unreadCount > 0 {
            parts.append("읽지 못한 폴더 \(count(comparison.unreadCount))개는 뺐습니다.")
        }
        if comparison.skippedVolumeCount > 0 {
            parts.append("안에 연결된 다른 디스크 \(count(comparison.skippedVolumeCount))개는 뺐습니다.")
        }
        return parts.joined(separator: " ")
    }

    /// 내용까지 비교하기로 했는데 확인하지 못한 것. 없으면 nil. 다른 안내에 가려지면 모두 확인한 것으로 알게 되므로 늘 함께 보인다.
    public static func contentGaps(_ comparison: FolderComparison) -> String? {
        guard let check = comparison.contentCheck else { return nil }
        var parts: [String] = []
        if check.checkedCount < check.totalCount {
            parts.append("내용은 \(count(check.totalCount))개 중 \(count(check.checkedCount))개만 확인했습니다.")
        }
        if check.unreadCount > 0 { parts.append("\(count(check.unreadCount))개는 내용을 읽지 못했습니다.") }
        if check.changedCount > 0 { parts.append("\(count(check.changedCount))개는 그사이 바뀌어 확인하지 못했습니다.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// 결과에 줄이 하나도 없을 때의 말. 아직 다 보지 않았거나 읽지 못한 것이 있으면 모두 같다고 하지 않는다.
    public static func noDifferences(_ comparison: FolderComparison) -> String {
        if let check = comparison.contentCheck, check.checkedCount < check.totalCount {
            return "지금까지 확인한 항목 중에는 다른 것이 없습니다."
        }
        let isComplete = comparison.unreadCount == 0 && contentGaps(comparison) == nil
        return isComplete ? "다른 항목이 없습니다." : "읽은 항목 중에는 다른 것이 없습니다."
    }

    /// 읽지 못한 폴더의 목록(풀이말). 없으면 nil.
    public static func unreadList(_ comparison: FolderComparison) -> String? {
        guard !comparison.unread.isEmpty else { return nil }
        return list(comparison.unread.map { "\(name(of: $0.side)): \($0.path)" }, total: comparison.unreadCount)
    }

    /// 내용을 읽지 못해 같은지 모르는 항목의 목록(풀이말). 없으면 nil.
    public static func unreadContentsList(_ comparison: FolderComparison) -> String? {
        guard let check = comparison.contentCheck, check.unreadCount > 0 else { return nil }
        return list(check.unread, total: check.unreadCount)
    }

    private static func list(_ lines: [String], total: Int) -> String {
        let shown = lines.prefix(20), rest = total - shown.count
        return (shown + (rest > 0 ? ["외 \(count(rest))개"] : [])).joined(separator: "\n")
    }

    public static func failure(_ failure: FolderComparer.Failure) -> String {
        switch failure {
        case .sameFolder: return "양쪽이 같은 폴더입니다. 서로 다른 폴더를 선택하세요."
        case .notFound(let side): return "\(name(of: side)) 폴더를 찾을 수 없습니다."
        case .permissionDenied(let side): return "\(name(of: side)) 폴더에 접근할 권한이 없습니다."
        case .unreadable(let side): return "\(name(of: side)) 폴더를 읽을 수 없습니다."
        case .disconnected(let side): return "비교하는 동안 \(name(of: side)) 폴더의 연결이 끊겼습니다."
        }
    }

    // MARK: - 복사

    /// 예: "오른쪽으로 12개 복사 (3.4GB)". 크기를 주지 않았거나 0이면 개수만, 복사할 것이 없으면 "오른쪽으로 복사".
    public static func copyButton(to side: FolderCompareSide, count: Int, bytes: Int64 = 0) -> String {
        guard count > 0 else { return "\(name(of: side))으로 복사" }
        return "\(name(of: side))으로 \(self.count(count))개 복사" + (bytes > 0 ? " (\(BrowserStatusText.bytes(bytes)))" : "")
    }

    public static func copying(to side: FolderCompareSide) -> String {
        "\(name(of: side))으로 복사하는 중…"
    }

    public static func copied(to side: FolderCompareSide, count: Int) -> String {
        "\(name(of: side))으로 \(self.count(count))개를 복사했습니다."
    }

    /// 지금 있는 항목을 대치하기 전에 묻는 말. 대치하는 것이 없으면 nil(묻지 않는다).
    public static func confirmation(_ plan: FolderCopyPlan) -> (title: String, details: String)? {
        guard plan.replacementCount > 0 else { return nil }
        let target = name(of: plan.side), source = name(of: plan.side.other)
        // NAS처럼 휴지통이 없는 위치에서는 작업이 영구 삭제를 따로 확인한다(`FileOperationWarning.permanentReplacement`).
        var details = ["\(source)에 있는 것으로 바꿉니다. 지금 있는 항목은 휴지통으로 옮기고, 휴지통을 쓸 수 없는 위치면 영구 삭제하기 전에 다시 묻습니다."]
        if plan.newerReplacementCount > 0 {
            details.append(plan.newerReplacementCount == plan.replacementCount
                ? "지금 \(target)에 있는 것이 더 최신입니다."
                : "그중 \(count(plan.newerReplacementCount))개는 지금 \(target)에 있는 것이 더 최신입니다.")
        }
        let added = plan.copies.count - plan.replacementCount
        if added > 0 { details.append("\(target)에 없는 항목 \(count(added))개도 함께 복사합니다.") }
        return ("\(target)에 있는 항목 \(count(plan.replacementCount))개를 바꿀까요?", details.joined(separator: "\n"))
    }

    public static func count(_ number: Int) -> String {
        IndexStatusText.format(number)
    }
}
