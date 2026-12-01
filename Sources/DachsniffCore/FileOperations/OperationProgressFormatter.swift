import Foundation

/// 진행률 창에 보여 줄 문자열. 로케일에 따라 달라지지 않게 직접 만든다(테스트와 줄 맞춤을 위해).
public enum OperationProgressFormatter {
    /// 1000 단위(Finder와 같다). 10 미만은 소수 한 자리("1.2GB"), 그 이상은 정수("12MB").
    public static func byteString(_ bytes: Int64) -> String {
        let units = ["KB", "MB", "GB", "TB"]
        guard bytes >= 1000 else { return "\(max(0, bytes))바이트" }
        var value = Double(bytes) / 1000
        var unit = 0
        while true {
            let rounded = value < 10 ? (value * 10).rounded() / 10 : value.rounded()
            // 999.9KB가 "1000KB"로 찍히지 않게 올림이 단위를 넘으면 한 단계 올린다.
            if rounded >= 1000, unit < units.count - 1 {
                value /= 1000
                unit += 1
                continue
            }
            let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
            return text + units[unit]
        }
    }

    /// "1.2GB / 3.4GB · 항목 12/40". 모르는 부분은 뺀다. 항목이 하나뿐이면 항목 수는 적지 않는다.
    public static func amountsText(_ progress: FileOperationProgress) -> String {
        var parts: [String] = []
        if let total = progress.totalBytes, total > 0 {
            parts.append("\(byteString(progress.completedBytes)) / \(byteString(total))")
        }
        if let total = progress.totalItems, total > 1 {
            parts.append("항목 \(progress.completedItems)/\(total)")
        } else if progress.totalItems == nil, progress.completedItems > 0 {
            parts.append("항목 \(progress.completedItems)")
        }
        return parts.joined(separator: " · ")
    }

    /// "약 3분 남음". 하루 이상은 구체적인 값을 말하지 않는다.
    public static func remainingText(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return "1초 미만 남음" }
        if seconds < 59.5 { return "약 \(Int(seconds.rounded()))초 남음" }
        if seconds < 3600 { return "약 \(Int((seconds / 60).rounded()))분 남음" }
        if seconds >= 86_400 { return "하루 이상 남음" }
        var hours = Int(seconds / 3600)
        var minutes = Int(((seconds - Double(hours) * 3600) / 60).rounded())
        if minutes == 60 {
            hours += 1
            minutes = 0
        }
        return minutes == 0 ? "약 \(hours)시간 남음" : "약 \(hours)시간 \(minutes)분 남음"
    }
}
