import Foundation

/// 현재 폴더의 이름만 검사한다. 초성만으로 된 낱말이 있을 때만 초성을 계산한다.
public struct FolderNameFilter: Sendable {
    private static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ".unicodeScalars)
    private let words: [String]
    private let consonants: [String]

    public init(_ text: String) {
        var words: [String] = []
        var consonants: [String] = []
        for word in text.split(whereSeparator: \.isWhitespace) {
            let scalars = String(word).precomposedStringWithCanonicalMapping.unicodeScalars
            if scalars.allSatisfy({ Self.initials.contains($0) || (0x1100...0x1112).contains($0.value) }) {
                consonants.append(Self.initialString(String(word)))
            } else {
                words.append(String(word))
            }
        }
        self.words = words
        self.consonants = consonants
    }

    public var isEmpty: Bool { words.isEmpty && consonants.isEmpty }

    public func matches(_ name: String) -> Bool {
        for word in words where name.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == nil {
            return false
        }
        guard !consonants.isEmpty else { return true }
        let initials = Self.initialString(name)
        return consonants.allSatisfy { initials.contains($0) }
    }

    /// 분해된 파일명도 완성형으로 맞추고, 공백과 문장 부호는 유지해 서로 다른 단어를 잇지 않는다.
    private static func initialString(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0xAC00...0xD7A3:
                result.append(initials[Int(scalar.value - 0xAC00) / (21 * 28)])
            case 0x1100...0x1112:
                result.append(initials[Int(scalar.value - 0x1100)])
            default:
                result.append(scalar)
            }
        }
        return String(result)
    }

    public func filter(_ items: [FileItem], isCancelled: () -> Bool) -> [FileItem]? {
        guard !isEmpty else { return items }
        var result: [FileItem] = []
        for (index, item) in items.enumerated() {
            if index.isMultiple(of: 128), isCancelled() { return nil }
            if matches(item.name) { result.append(item) }
        }
        return result
    }
}
