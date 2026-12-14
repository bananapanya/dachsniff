import Foundation

/// 설정과 빠른 검색 창에 같은 색인 상태를 표시한다.
public enum IndexStatusText {
    public static func describe(_ status: QuickSearchEngine.Status) -> String {
        var parts = [progressText(status)]
        if status.permissionDeniedCount > 0 {
            parts.append("읽지 못한 폴더 \(format(status.permissionDeniedCount))개")
        }
        return parts.joined(separator: " · ")
    }

    public static func progressText(_ status: QuickSearchEngine.Status) -> String {
        switch status.state {
        case .idle: return "색인 준비 중"
        case .loading: return "색인 불러오는 중…"
        case .building(let progress): return "색인 중… \(format(progress.entries))개"
        case .catchingUp: return "변경 사항 반영 중 · \(format(status.entryCount))개 항목"
        case .ready: return "색인 완료 · \(format(status.entryCount))개 항목"
        case .stopped: return "색인 중지됨"
        }
    }

    // MARK: - 볼륨 루트

    /// 경로로 정하는 볼륨 표시 이름(마지막 경로 성분). 앱은 볼륨 목록의 이름을 먼저 쓴다.
    public static func volumeName(ofPath path: String) -> String {
        let trimmed = CanonicalPath.trimmed(path)
        return trimmed == "/" ? "/" : CanonicalPath.lastComponent(of: trimmed)
    }

    /// 지금 훑고 있는 볼륨 문구. 없으면 nil.
    /// 예: "USB 색인 중 · 항목 12,345", "USB 외 1개 볼륨 색인 중 · 항목 40,000"(항목은 훑는 볼륨들의 합).
    public static func scanningVolumes(
        _ status: QuickSearchEngine.Status,
        name: (String) -> String = volumeName(ofPath:)
    ) -> String? {
        let scanning = orderedScanning(status)
        guard let first = scanning.first else { return nil }
        let entries = scanning.reduce(0) { $0 + (status.scanningVolumes[$1]?.entries ?? 0) }
        let subject = scanning.count == 1 ? name(first) : "\(name(first)) 외 \(scanning.count - 1)개 볼륨"
        return "\(subject) 색인 중 · 항목 \(format(entries))"
    }

    /// 색인에 든 볼륨 목록(설정 창). 없으면 nil. 예: "USB, NAS(색인 중 1,234개)".
    public static func indexedVolumes(
        _ status: QuickSearchEngine.Status,
        name: (String) -> String = volumeName(ofPath:)
    ) -> String? {
        guard !status.volumeRoots.isEmpty else { return nil }
        let parts = status.volumeRoots.map { root -> String in
            guard let progress = status.scanningVolumes[root] else { return name(root) }
            return "\(name(root))(색인 중 \(format(progress.entries))개)"
        }
        return parts.joined(separator: ", ")
    }

    /// 훑는 볼륨을 넣은 순서(`volumeRoots`)대로. 목록에 없는 것은 경로순으로 뒤에 둔다.
    private static func orderedScanning(_ status: QuickSearchEngine.Status) -> [String] {
        let known = status.volumeRoots.filter { status.scanningVolumes[$0] != nil }
        let rest = status.scanningVolumes.keys.filter { !known.contains($0) }.sorted()
        return known + rest
    }

    /// 세 자리마다 쉼표(언어 설정과 무관하게 같은 모양).
    static func format(_ number: Int) -> String {
        let digits = String(abs(number))
        var grouped = ""
        for (index, character) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { grouped.append(",") }
            grouped.append(character)
        }
        return number < 0 ? "-" + grouped : grouped
    }
}
