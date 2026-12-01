import Foundation

/// 컬럼 보기의 컬럼 줄(첫 컬럼 폴더 → 가장 깊은 폴더) 계산.
///
/// 컬럼 보기의 탐색 모델:
/// - 첫 컬럼은 `root` 폴더의 내용이다. 그 뒤 컬럼은 앞 컬럼에서 선택한 폴더의 내용이다.
/// - 가장 깊은 폴더 컬럼의 폴더가 칸의 "현재 폴더"다(경로 바와 이력이 가리키는 곳).
/// - 다른 곳에서 폴더로 이동하면(사이드바, 경로 바, 뒤로 가기) 그 폴더가 지금 `root`와 같거나
///   그 아래면 `root`를 유지하고 그 사이 컬럼을 채운다. 밖이면 그 폴더가 새 `root`가 된다.
public enum ColumnChain {
    /// 새로 보여 줄 컬럼 줄과, 이미 있는 컬럼 중 그대로 둘 앞부분의 개수.
    public struct Plan: Equatable {
        public let root: URL
        /// 첫 컬럼부터 가장 깊은 폴더까지. 항상 하나 이상이다.
        public let directories: [URL]
        /// 기존 컬럼 중 앞에서부터 다시 읽지 않고 남길 수 있는 개수.
        public let reusableCount: Int
    }

    /// `root`부터 `target`까지의 폴더들(양끝 포함). `target`이 `root` 아래가 아니면 nil.
    public static func directories(from root: URL, to target: URL) -> [URL]? {
        let rootComponents = components(root)
        let targetComponents = components(target)
        guard targetComponents.count >= rootComponents.count,
              Array(targetComponents.prefix(rootComponents.count)) == rootComponents else { return nil }

        var result = [normalized(root)]
        var current = normalized(root)
        for component in targetComponents.dropFirst(rootComponents.count) {
            current = current.appendingPathComponent(component, isDirectory: true)
            result.append(current)
        }
        return result
    }

    /// `target`을 보여 주기 위한 계획. `root`가 nil이면 `currentRoot`를 유지할 수 있을 때 유지하고,
    /// 아니면 `target`을 새 `root`로 삼는다. `existing`은 지금 보이는 폴더 컬럼들이다.
    public static func plan(showing target: URL, root explicitRoot: URL? = nil, currentRoot: URL?, existing: [URL]) -> Plan {
        let candidates = [explicitRoot, currentRoot].compactMap { $0 }
        for root in candidates {
            if let chain = directories(from: root, to: target) {
                return Plan(root: chain[0], directories: chain, reusableCount: commonPrefixCount(existing, chain))
            }
        }
        let root = normalized(target)
        return Plan(root: root, directories: [root], reusableCount: commonPrefixCount(existing, [root]))
    }

    /// 두 줄의 앞부분 중 같은 폴더가 이어지는 개수.
    public static func commonPrefixCount(_ lhs: [URL], _ rhs: [URL]) -> Int {
        var count = 0
        while count < min(lhs.count, rhs.count), isSame(lhs[count], rhs[count]) {
            count += 1
        }
        return count
    }

    public static func isSame(_ lhs: URL, _ rhs: URL) -> Bool {
        components(lhs) == components(rhs)
    }

    // MARK: - 정규화

    /// 경로 구성 요소. 끝의 `/`, `.`/`..`, 한글 정규화(NFC/NFD) 차이를 없앤다.
    /// 심볼릭 링크는 풀지 않는다(사용자가 들어온 경로를 그대로 보여 주기 위해).
    static func components(_ url: URL) -> [String] {
        url.standardizedFileURL.pathComponents.map { $0.precomposedStringWithCanonicalMapping }
    }

    static func normalized(_ url: URL) -> URL {
        URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true)
    }
}

/// 컬럼 하나에서 선택이 바뀌었을 때 그 오른쪽에 무엇을 보여 줄지.
public enum ColumnFollower: Equatable {
    /// 아무것도 없다(선택 없음, 여러 개 선택).
    case none
    /// 선택한 폴더의 내용 컬럼.
    case directory(URL)
    /// 선택한 파일(패키지 포함)의 미리보기 컬럼.
    case preview(FileItem)

    public init(selection: [FileItem]) {
        guard selection.count == 1, let item = selection.first else {
            self = .none
            return
        }
        self = item.isBrowsable ? .directory(item.url) : .preview(item)
    }
}
