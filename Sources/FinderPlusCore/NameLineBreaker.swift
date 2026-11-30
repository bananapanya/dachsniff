import Foundation
import CoreText

/// 아이콘 아래 이름을 Finder처럼 나눈다: 앞줄은 폭에 맞춰 줄을 바꾸고,
/// 마지막 줄에 다 들어가지 않으면 그 줄을 가운데 생략(…)해 확장자가 보이게 한다.
public enum NameLineBreaker {
    public static let ellipsis = "…"

    /// `text`를 `width`(포인트) 안에 최대 `maxLines` 줄로 나눈다. 빈 문자열이면 빈 배열.
    public static func lines(for text: String, font: CTFont, width: CGFloat, maxLines: Int = 2) -> [String] {
        guard !text.isEmpty else { return [] }
        guard maxLines > 0, width > 0 else { return [] }

        let string = text as NSString
        let typesetter = CTTypesetterCreateWithAttributedString(attributed(text, font))
        var lines: [String] = []
        var start = 0
        while start < string.length {
            if lines.count == maxLines - 1 {
                let rest = trimmed(string.substring(from: start))
                if !rest.isEmpty { lines.append(truncatingMiddle(rest, font: font, width: width)) }
                break
            }
            var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
            if count <= 0 {
                // 한 글자도 안 들어가는 폭: 글자 하나라도 놓아 무한 반복을 막는다.
                count = string.rangeOfComposedCharacterSequence(at: start).length
            }
            let line = trimmed(string.substring(with: NSRange(location: start, length: count)))
            if !line.isEmpty { lines.append(line) }
            start += count
        }
        return lines
    }

    /// 폭에 들어가도록 가운데를 생략한다. 앞을 반, 뒤를 반 남긴다(글자 단위, 앞이 하나 더 많을 수 있다).
    public static func truncatingMiddle(_ text: String, font: CTFont, width: CGFloat) -> String {
        guard self.width(of: text, font: font) > width else { return text }
        let characters = Array(text)
        func candidate(_ kept: Int) -> String {
            String(characters.prefix((kept + 1) / 2)) + ellipsis + String(characters.suffix(kept / 2))
        }
        var low = 0, high = characters.count - 1
        var best = ellipsis
        while low <= high {
            let middle = (low + high) / 2
            let text = candidate(middle)
            if self.width(of: text, font: font) <= width {
                best = text
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return best
    }

    public static func width(of text: String, font: CTFont) -> CGFloat {
        let line = CTLineCreateWithAttributedString(attributed(text, font))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func attributed(_ text: String, _ font: CTFont) -> CFAttributedString {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        return NSAttributedString(string: text, attributes: [key: font]) as CFAttributedString
    }

    private static func trimmed(_ text: String) -> String {
        var result = text
        while let last = result.last, last.isWhitespace || last.isNewline {
            result.removeLast()
        }
        return result
    }
}
