import Foundation

/// 디렉터리의 자식 하나. 자동완성은 이름과 폴더 여부만 필요하다.
public struct DirectoryChild: Equatable {
    public let name: String
    public let isDirectory: Bool
    /// `.app` 같은 패키지. 경로 막대로 들어갈 폴더가 아니라서 후보에서 뺀다.
    public let isPackage: Bool

    public init(name: String, isDirectory: Bool, isPackage: Bool = false) {
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
    }
}

/// 자동완성 결과.
public struct PathCompletion: Equatable {
    public struct Candidate: Equatable {
        /// 폴더 이름(파일 시스템에 있는 그대로).
        public let name: String
        /// 경로 막대에 넣을 문자열. 사용자가 입력한 형태(`~` 포함)를 유지하고 `/`로 끝난다.
        public let text: String
        public let url: URL
    }

    /// 후보. 대소문자까지 일치하는 접두사 일치가 먼저, 그다음 이름순.
    public let candidates: [Candidate]
    /// Tab을 눌렀을 때 경로 막대에 넣을 문자열. 후보가 하나면 그 후보(`/` 포함),
    /// 여럿이면 후보 이름의 공통 접두사까지, 더 채울 게 없으면 입력 그대로.
    public let commonPrefix: String
}

/// 경로 막대에 입력한 글자로 폴더 이름을 자동완성한다("경로 자동완성").
///
/// 마지막 `/` 뒤의 글자를 그 폴더의 자식 중 폴더(패키지 제외)와 맞춰 본다.
/// 대소문자를 구분하지 않고, 한글은 NFC/NFD 어느 쪽이든 같게 본다. 자모 단위로 비교하므로
/// 입력 중인 미완성 글자("하")도 "한글"과 맞는다(마지막 글자만). `.`으로 시작하는 폴더는 입력한 조각이
/// `.`으로 시작할 때만 후보에 넣는다. 디렉터리 읽기는 주입받은 `lister`로 하며 동기 호출이다.
public struct PathCompleter {
    /// 폴더 경로(절대 경로)의 자식을 돌려준다. 폴더를 읽을 수 없으면 nil.
    public typealias Lister = (String) -> [DirectoryChild]?

    private let homeDirectory: String
    private let lister: Lister

    public init(homeDirectory: String = NSHomeDirectory(), lister: @escaping Lister = PathCompleter.fileSystemLister) {
        self.homeDirectory = homeDirectory
        self.lister = lister
    }

    /// `FileManager` 기반 기본 lister. 심볼릭 링크는 가리키는 대상 기준으로 폴더 여부를 판단한다.
    public static let fileSystemLister: Lister = { path in
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isPackageKey], options: []) else { return nil }
        return urls.map { child in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: child.path, isDirectory: &isDirectory)
            let isPackage = (try? child.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            return DirectoryChild(name: child.lastPathComponent, isDirectory: isDirectory.boolValue, isPackage: isPackage)
        }
    }

    public func completions(for input: String, limit: Int = 100) -> PathCompletion {
        let typed = String(input.drop { $0.isWhitespace || $0.isNewline })
        let unchanged = PathCompletion(candidates: [], commonPrefix: input)
        guard !typed.isEmpty else { return unchanged }

        // "~"만 입력했으면 홈 폴더로 들어가는 "~/"를 제안한다.
        if typed == "~" {
            let candidate = PathCompletion.Candidate(name: "~", text: "~/", url: URL(fileURLWithPath: home, isDirectory: true))
            return PathCompletion(candidates: [candidate], commonPrefix: "~/")
        }
        guard typed.hasPrefix("/") || typed.hasPrefix("~/"), let slash = typed.lastIndex(of: "/") else { return unchanged }

        let directoryText = String(typed[...slash])
        let fragment = String(typed[typed.index(after: slash)...])
        let directoryPath = directoryText.hasPrefix("~") ? home + directoryText.dropFirst() : directoryText
        guard let children = lister(directoryPath) else { return unchanged }

        let showsHidden = fragment.hasPrefix(".")
        let matches = children
            .filter { $0.isDirectory && !$0.isPackage && (showsHidden || !$0.name.hasPrefix(".")) }
            .filter { Self.hasPrefix($0.name, fragment, caseInsensitive: true) }
            .sorted { lhs, rhs in
                let lhsExact = Self.hasPrefix(lhs.name, fragment, caseInsensitive: false)
                let rhsExact = Self.hasPrefix(rhs.name, fragment, caseInsensitive: false)
                if lhsExact != rhsExact { return lhsExact }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        guard !matches.isEmpty else { return unchanged }

        let candidates = matches.prefix(max(limit, 0)).map { child in
            PathCompletion.Candidate(
                name: child.name,
                text: directoryText + child.name + "/",
                url: URL(fileURLWithPath: directoryPath + child.name, isDirectory: true).standardizedFileURL)
        }
        let prefix = Self.commonPrefix(of: matches.map(\.name))
        // 후보가 하나면 이름 전체(+"/"), 여럿이면 공통 접두사. 입력보다 짧아지지는 않는다.
        let tab: String
        if matches.count == 1 {
            tab = directoryText + matches[0].name + "/"
        } else if prefix.count > fragment.precomposedStringWithCanonicalMapping.count {
            tab = directoryText + prefix
        } else {
            tab = typed
        }
        return PathCompletion(candidates: Array(candidates), commonPrefix: tab)
    }

    // MARK: - 보조

    private var home: String {
        homeDirectory.count > 1 && homeDirectory.hasSuffix("/") ? String(homeDirectory.dropLast()) : homeDirectory
    }

    /// `name`이 `fragment`로 시작하는지. NFC/NFD 차이는 무시하고, 마지막 글자만 자모 단위로 비교해
    /// 입력 중인 미완성 한글("하")이 "한"으로 시작하는 이름과 맞게 한다.
    /// 마지막 글자 앞은 글자 전체를 비교하므로 완성된 "한"은 "하나"와 맞지 않는다.
    private static func hasPrefix(_ name: String, _ fragment: String, caseInsensitive: Bool) -> Bool {
        let name = Array(name.precomposedStringWithCanonicalMapping)
        let fragment = Array(fragment.precomposedStringWithCanonicalMapping)
        guard let last = fragment.last else { return true }
        guard fragment.count <= name.count else { return false }

        func fold(_ text: String) -> String { caseInsensitive ? text.lowercased() : text }
        for position in 0..<(fragment.count - 1) where fold(String(name[position])) != fold(String(fragment[position])) {
            return false
        }
        let candidate = fold(String(name[fragment.count - 1]).decomposedStringWithCanonicalMapping)
        // `String.hasPrefix`는 글자(자소 클러스터) 단위라 "한"이 "하"로 시작하지 않는 것으로 보므로 스칼라로 비교한다.
        return candidate.unicodeScalars.starts(with: fold(String(last).decomposedStringWithCanonicalMapping).unicodeScalars)
    }

    /// 대소문자와 NFC/NFD를 무시한 글자 단위 공통 접두사. 글자는 첫 이름의 것을 쓴다.
    private static func commonPrefix(of names: [String]) -> String {
        guard let first = names.first else { return "" }
        var prefix = Array(first.precomposedStringWithCanonicalMapping)
        for name in names.dropFirst() {
            let other = Array(name.precomposedStringWithCanonicalMapping)
            var length = 0
            while length < min(prefix.count, other.count),
                  String(prefix[length]).lowercased() == String(other[length]).lowercased() {
                length += 1
            }
            prefix.removeSubrange(length...)
        }
        return String(prefix)
    }
}
