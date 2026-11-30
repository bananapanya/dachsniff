import Foundation

/// 퀵서치 색인 상태를 설정 창의 한 줄로 적는다. 예: "준비됨 · 1,234,567개 항목 · 읽지 못한 폴더 3개".
public enum IndexStatusText {
    public static func describe(_ status: QuickSearchEngine.Status) -> String {
        var parts: [String]
        switch status.state {
        case .idle: parts = ["색인 준비 중"]
        case .loading: parts = ["색인 불러오는 중…"]
        case .building(let progress): parts = ["색인 중… \(format(progress.entries))개"]
        case .catchingUp: parts = ["변경 사항 반영 중…", "\(format(status.entryCount))개 항목"]
        case .ready: parts = ["준비됨", "\(format(status.entryCount))개 항목"]
        case .stopped: parts = ["색인 멈춤"]
        }
        if status.permissionDeniedCount > 0 {
            parts.append("읽지 못한 폴더 \(format(status.permissionDeniedCount))개")
        }
        return parts.joined(separator: " · ")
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
