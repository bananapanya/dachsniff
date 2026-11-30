import Foundation

/// 정보 가져오기 창에 쓰는 문구. 날짜·크기 형식은 지역 설정을 따르므로 문구의 틀만 여기서 정한다.
public enum InfoText {
    /// 긴 크기 설명. 예: "12,345바이트(디스크 상의 16KB)", 폴더는 뒤에 ", 항목 3개".
    public static func sizeDescription(
        logical: Int64,
        onDisk: Int64?,
        itemCount: Int? = nil,
        locale: Locale = .current
    ) -> String {
        let numbers = NumberFormatter()
        numbers.locale = locale
        numbers.numberStyle = .decimal
        var text = "\(numbers.string(from: NSNumber(value: logical)) ?? String(logical))바이트"
        if let onDisk {
            text += "(디스크 상의 \(shortSize(onDisk)))"
        }
        if let itemCount {
            text += ", 항목 \(numbers.string(from: NSNumber(value: itemCount)) ?? String(itemCount))개"
        }
        return text
    }

    /// 짧은 크기. 예: "1.3MB". 0은 형식기가 지역에 따라 "Zero KB"처럼 적으므로 직접 적는다.
    public static func shortSize(_ bytes: Int64) -> String {
        if bytes == 0 { return "0바이트" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// 여러 항목 요약의 제목. 예: "항목 3개(폴더 1개)".
    public static func summaryTitle(count: Int, folderCount: Int) -> String {
        folderCount > 0 && folderCount < count ? "항목 \(count)개(폴더 \(folderCount)개)" : "항목 \(count)개"
    }

    /// 여러 항목의 공통 위치. 모두 같은 폴더에 있으면 그 경로, 아니면 nil.
    public static func commonParentPath(_ urls: [URL]) -> String? {
        let parents = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        return parents.count == 1 ? parents.first : nil
    }

    /// iCloud 상태 설명. iCloud 항목이 아니면 nil.
    public static func cloudDescription(_ info: CloudSyncInfo) -> String? {
        let base: String
        switch info.state {
        case .notInCloud: return nil
        case .current: base = "iCloud Drive에 있음, 이 Mac에 다운로드됨"
        case .downloading(let percent): base = "다운로드 중" + percentText(percent)
        case .uploading(let percent): base = "업로드 중" + percentText(percent)
        case .notDownloaded: base = "iCloud Drive에만 있음(다운로드되지 않음)"
        case .error(let message):
            base = message.map { "동기화 오류: \($0)" } ?? "동기화 오류"
        }
        return info.isShared ? "\(base) · 공유됨" : base
    }

    private static func percentText(_ percent: Double?) -> String {
        guard let percent else { return "…" }
        return "(\(Int(percent.rounded()))%)"
    }
}

extension FileAccess {
    /// 권한 팝업에 보여줄 선택지. "쓰기 전용(드롭 상자)"은 폴더에만 주고,
    /// 파일이 이미 그 상태면 현재 값을 보여주기 위해 남긴다.
    public static func choices(isDirectory: Bool, current: FileAccess? = nil) -> [FileAccess] {
        if isDirectory || current == .writeOnly { return allCases }
        return allCases.filter { $0 != .writeOnly }
    }
}
