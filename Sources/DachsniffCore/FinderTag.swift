import Foundation

/// Finder 태그의 색 식별자. AppKit 색으로의 대응은 UI가 정한다.
/// raw 값은 Finder의 색 레이블 번호이며 xattr에도 이 번호로 저장된다.
public enum TagColor: Int, CaseIterable, Codable {
    case none = 0
    case gray = 1
    case green = 2
    case purple = 3
    case blue = 4
    case yellow = 5
    case red = 6
    case orange = 7

    public var labelNumber: Int { rawValue }

    public init?(labelNumber: Int) {
        self.init(rawValue: labelNumber)
    }

    /// Finder가 보여주는 순서(빨강부터 회색까지). `.none`은 없다.
    public static let finderOrder: [TagColor] = [.red, .orange, .yellow, .green, .blue, .purple, .gray]

    /// 현재 언어의 표준 태그 이름. `.none`은 nil.
    public var standardName: String? {
        switch self {
        case .none: return nil
        case .red: return "빨간색"
        case .orange: return "주황색"
        case .yellow: return "노란색"
        case .green: return "초록색"
        case .blue: return "파란색"
        case .purple: return "보라색"
        case .gray: return "회색"
        }
    }

    /// 다른 언어로 저장된 표준 태그를 같은 태그로 알아보기 위한 영문 이름.
    fileprivate var englishName: String? {
        switch self {
        case .none: return nil
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .gray: return "Gray"
        }
    }
}

/// 이름과 색으로 이루어진 태그.
public struct FinderTag: Hashable, Codable {
    public let name: String
    public let color: TagColor

    public init(name: String, color: TagColor = .none) {
        self.name = name
        self.color = color
    }

    /// xattr 배열에 저장하는 문자열: `이름` 또는 `이름\n색번호`.
    var storageString: String {
        color == .none ? name : "\(name)\n\(color.labelNumber)"
    }

    init(storageString: String) {
        let parts = storageString.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        name = String(parts.first ?? "")
        color = parts.count > 1 ? Int(parts[1]).flatMap(TagColor.init(labelNumber:)) ?? .none : .none
    }

    /// 같은 태그인지. 표준 색 태그는 저장된 언어가 달라도("Red"/"빨간색") 색이 같으면 같은 태그다.
    public func isSameTag(as other: FinderTag) -> Bool {
        if name == other.name { return true }
        return color != .none && color == other.color && isStandardName && other.isStandardName
    }

    private var isStandardName: Bool {
        name == color.standardName || name == color.englishName
    }

    /// Spotlight(`kMDItemUserTags`)에서 이 태그로 볼 이름들. 표준 색 태그는 다른 언어로 붙인 것도 찾도록
    /// 현지화 이름과 영문 이름 둘 다, 그 밖의 태그는 자기 이름 하나.
    public var searchNames: [String] {
        guard color != .none, isStandardName, let standard = color.standardName, let english = color.englishName else {
            return [name]
        }
        return standard == english ? [standard] : [standard, english]
    }
}

public enum StandardTags {
    /// 표준 색 태그 7개(빨강, 주황, 노랑, 초록, 파랑, 보라, 회색 순).
    public static let all: [FinderTag] = TagColor.finderOrder.map {
        FinderTag(name: $0.standardName ?? "", color: $0)
    }

    public static func tag(for color: TagColor) -> FinderTag? {
        all.first { $0.color == color }
    }
}
