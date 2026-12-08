/// 앱 버전("0.2.1"). 숫자를 앞에서부터 비교하고, 없는 자리는 0으로 본다("1.2" == "1.2.0").
public struct AppVersion: Comparable, CustomStringConvertible {
    private let components: [Int]
    public let description: String

    /// 숫자와 점으로만 된 것만 받는다. 나머지(빈 문자열, "1.0-beta")는 nil.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        var components: [Int] = []
        for part in parts {
            guard part.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }), let number = Int(part) else { return nil }
            components.append(number)
        }
        while components.count > 1, components.last == 0 { components.removeLast() }
        self.components = components
        description = text
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool { lhs.components == rhs.components }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}
