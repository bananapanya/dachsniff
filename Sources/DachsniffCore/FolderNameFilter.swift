import Foundation

/// 현재 폴더의 이름만 검사한다. 한글 낱말이 있을 때만 이름을 자모나 초성으로 푼다.
public struct FolderNameFilter: Sendable {
    private static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ".unicodeScalars)
    private let words: [String]
    /// 한글 낱말은 누른 자모로 견준다. "보고서"를 치는 도중의 "복"이나 "보ㄱ"도 맞아야 목록이 깜박이지 않는다.
    private let keystrokes: [String]
    private let consonants: [String]

    public init(_ text: String) {
        var words: [String] = []
        var keystrokes: [String] = []
        var consonants: [String] = []
        for word in text.split(whereSeparator: \.isWhitespace).map(String.init) {
            let scalars = word.precomposedStringWithCanonicalMapping.unicodeScalars
            if scalars.allSatisfy({ Self.initials.contains($0) || (0x1100...0x1112).contains($0.value) }) {
                consonants.append(Self.initialString(word))
            } else if let typed = HangulKeystrokes.query(word) {
                keystrokes.append(typed)
            } else {
                words.append(word)
            }
        }
        self.words = words
        self.keystrokes = keystrokes
        self.consonants = consonants
    }

    public var isEmpty: Bool { words.isEmpty && keystrokes.isEmpty && consonants.isEmpty }

    public func matches(_ name: String) -> Bool {
        guard words.allSatisfy({ Self.contains(name, $0) }) else { return false }
        if !keystrokes.isEmpty {
            let typed = HangulKeystrokes.expand(name)
            guard keystrokes.allSatisfy({ Self.contains(typed, $0) }) else { return false }
        }
        guard !consonants.isEmpty else { return true }
        let initials = Self.initialString(name)
        return consonants.allSatisfy { initials.contains($0) }
    }

    private static func contains(_ text: String, _ word: String) -> Bool {
        text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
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
