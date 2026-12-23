import Foundation

/// 탐색 화면 아래 상태 줄의 문구.
///
/// - 왼쪽: 항목 수와 선택, 그리고 크기. 선택이 없으면 지금 폴더 전체의 크기(색인으로 센 값), 있으면 고른 항목의 합.
///   크기를 모르는 항목(색인 밖의 폴더)이 섞이면 합을 적지 않는다(틀린 합보다 없는 편이 낫다).
/// - 오른쪽: 지금 폴더가 있는 볼륨 이름과 남은 공간(Finder처럼 지울 수 있는 공간 포함).
public enum BrowserStatusText {
    public static func items(total: Int, selected: Int, selectedBytes: Int64?, folderBytes: Int64?) -> String {
        if selected > 0 {
            let base = "\(count(total))개 중 \(count(selected))개 선택"
            return selectedBytes.map { "\(base) · \(bytes($0))" } ?? base
        }
        let base = "\(count(total))개 항목"
        return folderBytes.map { "\(base) · \(bytes($0))" } ?? base
    }

    /// 고른 항목의 크기 합. 하나라도 크기를 모르면 nil.
    public static func selectedBytes(_ items: [FileItem]) -> Int64? {
        var sum: Int64 = 0
        for item in items {
            guard let size = item.size else { return nil }
            sum &+= size
        }
        return sum
    }

    public static func volume(name: String?, availableBytes: Int64?) -> String {
        switch (name, availableBytes) {
        case let (name?, available?): return "\(name) · \(bytes(available)) 사용 가능"
        case let (nil, available?): return "\(bytes(available)) 사용 가능"
        case let (name?, nil): return name
        case (nil, nil): return ""
        }
    }

    /// 천 단위로 끊은 개수. 예: "12,345".
    public static func count(_ number: Int) -> String {
        IndexStatusText.format(number)
    }

    public static func bytes(_ count: Int64) -> String {
        formatter.string(fromByteCount: count)
    }

    private static let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()
}
