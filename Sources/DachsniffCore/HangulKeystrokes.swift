import Foundation

/// 한글을 두벌식에서 누르는 자모의 나열로 푼다. "값" → "ㄱㅏㅂㅅ", "과" → "ㄱㅗㅏ".
///
/// 된소리(ㄲ 등)와 ㅒ·ㅖ는 ⇧와 함께 한 번에 누르므로 풀지 않는다.
enum HangulKeystrokes {
    private static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    private static let vowels = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    private static let finals = Array("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
    private static let compounds: [Character: String] = [
        "ㅘ": "ㅗㅏ", "ㅙ": "ㅗㅐ", "ㅚ": "ㅗㅣ", "ㅝ": "ㅜㅓ", "ㅞ": "ㅜㅔ", "ㅟ": "ㅜㅣ", "ㅢ": "ㅡㅣ",
        "ㄳ": "ㄱㅅ", "ㄵ": "ㄴㅈ", "ㄶ": "ㄴㅎ", "ㄺ": "ㄹㄱ", "ㄻ": "ㄹㅁ", "ㄼ": "ㄹㅂ", "ㄽ": "ㄹㅅ",
        "ㄾ": "ㄹㅌ", "ㄿ": "ㄹㅍ", "ㅀ": "ㄹㅎ", "ㅄ": "ㅂㅅ",
    ]

    /// 한글이 아닌 글자는 그대로 둔다. 디스크의 이름은 풀어쓴 형태(NFD)일 수 있어 먼저 합친다.
    static func expand(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { $0.value >= 0x1100 }) else { return text }
        var result = ""
        for character in text.precomposedStringWithCanonicalMapping {
            guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
                  (0xAC00...0xD7A3).contains(scalar.value) else {
                append(character, to: &result)
                continue
            }
            let index = Int(scalar.value - 0xAC00)
            append(initials[index / 588], to: &result)
            append(vowels[index % 588 / 28], to: &result)
            if index % 28 > 0 { append(finals[index % 28 - 1], to: &result) }
        }
        return result
    }

    /// 검색어를 누른 자모로 푼다. 한글이 없으면 nil이고, 이때는 이름도 풀지 않고 그대로 견준다.
    static func query(_ text: String) -> String? {
        let typed = expand(text)
        let hasJamo = text.unicodeScalars.contains { (0x3131...0x3163).contains($0.value) }
        return hasJamo || typed != text ? typed : nil
    }

    private static func append(_ character: Character, to result: inout String) {
        if let split = compounds[character] { result += split } else { result.append(character) }
    }
}
