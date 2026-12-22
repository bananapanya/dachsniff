import Foundation

/// 사용자가 입력한 검색어를 Spotlight 메타데이터 질의 문자열로 바꾼다.
/// 결과는 `NSPredicate(fromMetadataQueryString:)`로 `NSMetadataQuery`에 넣는다.
///
/// 규칙:
/// - 공백으로 나눈 낱말은 모두 맞아야 한다(AND). 큰따옴표로 묶으면 공백을 포함한 한 낱말이다.
/// - `*`·`?`가 없는 낱말은 이름 어디에든 들어 있으면 맞는다(부분 일치).
/// - `*`(여러 글자)·`?`(한 글자)가 있는 낱말은 이름 전체와 맞춰 본다(`*.pdf`, `보고서??.txt`).
///   와일드카드만으로 된 낱말(`*`)은 조건이 아니므로 뺀다.
/// - 대소문자와 발음 기호를 가리지 않는다.
/// - `includesContent`면 낱말마다 "이름에 있거나 내용에 그 낱말(로 시작하는 단어)이 있거나"로 넓힌다.
public enum SpotlightQueryString {
    /// 질의 문자열. 조건이 될 낱말이 없으면 nil(검색하지 않는다).
    public static func make(text: String, includesContent: Bool) -> String? {
        let clauses = terms(in: text).compactMap { term -> String? in
            guard !isWildcardOnly(term) else { return nil }
            let name = nameClause(for: term)
            guard includesContent else { return name }
            return "(\(name) || \(contentClause(for: term)))"
        }
        guard !clauses.isEmpty else { return nil }
        return clauses.joined(separator: " && ")
    }

    /// 태그가 붙은 항목을 찾는 질의(Finder 사이드바의 태그 누르기). 대소문자를 가리지 않는다.
    public static func tagQuery(for tag: FinderTag) -> String {
        let clauses = tag.searchNames.map { "kMDItemUserTags == \"\(escape($0, keepingWildcards: false))\"c" }
        return clauses.count == 1 ? clauses[0] : "(\(clauses.joined(separator: " || ")))"
    }

    // MARK: - 낱말

    /// 공백으로 나누되 큰따옴표 안은 한 낱말로 둔다. 닫지 않은 따옴표는 끝까지 한 낱말이다.
    static func terms(in text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false

        func flush() {
            let term = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !term.isEmpty { result.append(term) }
            current = ""
        }

        // NUL은 질의를 거기서 끊어 예외를 낸다.
        for character in String(text.unicodeScalars.filter { $0 != "\0" }) {
            if character == "\"" {
                if inQuotes {
                    inQuotes = false
                    flush()
                } else {
                    flush()
                    inQuotes = true
                }
            } else if !inQuotes, character.isWhitespace {
                flush()
            } else {
                current.append(character)
            }
        }
        flush()
        return result
    }

    static func hasWildcards(_ term: String) -> Bool {
        term.contains("*") || term.contains("?")
    }

    private static func isWildcardOnly(_ term: String) -> Bool {
        term.allSatisfy { $0 == "*" || $0 == "?" || $0.isWhitespace }
    }

    // MARK: - 조건

    static func nameClause(for term: String) -> String {
        let pattern = hasWildcards(term)
            ? escape(term, keepingWildcards: true)
            : "*" + escape(term, keepingWildcards: false) + "*"
        return "kMDItemFSName == \"\(pattern)\"cd"
    }

    /// 내용은 단어 단위(`w`)로 찾는다. 와일드카드가 없으면 그 낱말로 시작하는 단어까지 맞춘다.
    static func contentClause(for term: String) -> String {
        let pattern = hasWildcards(term)
            ? escape(term, keepingWildcards: true)
            : escape(term, keepingWildcards: false) + "*"
        return "kMDItemTextContent == \"\(pattern)\"cdw"
    }

    /// 큰따옴표 값 안에 넣을 수 있게 백슬래시로 escape한다.
    /// `keepingWildcards`가 false면 `*`·`?`도 글자 그대로 찾도록 escape한다.
    static func escape(_ term: String, keepingWildcards: Bool) -> String {
        // 글자(Character)로 보면 `"` 뒤에 결합 문자가 붙은 것을 놓치므로 스칼라로 본다.
        var escaped = String.UnicodeScalarView()
        for scalar in term.unicodeScalars {
            switch scalar {
            case "\\", "\"":
                escaped.append("\\")
            case "*" where !keepingWildcards, "?" where !keepingWildcards:
                escaped.append("\\")
            default:
                break
            }
            escaped.append(scalar)
        }
        return String(escaped)
    }
}
