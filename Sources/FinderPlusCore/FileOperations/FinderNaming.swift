import Foundation

/// 한국어 macOS Finder와 같은 이름 규칙.
/// `isTaken`은 후보 이름이 이미 쓰였는지 알려 준다(보통 대상 폴더에 그 이름의 항목이 있는지).
public enum FinderNaming {
    public static let duplicateSuffix = "복사본"
    public static let aliasSuffix = "가상본"
    public static let untitledFolder = "무제 폴더"
    public static let multipleArchiveBase = "아카이브"

    // MARK: - 확장자

    /// 이름을 본체와 확장자(점 제외)로 나눈다. 일반 폴더는 확장자가 없는 것으로 본다(패키지는 있다).
    /// 점으로 시작하는 이름(".zshrc"), 공백이 든 꼬리("a.b c")는 확장자로 보지 않는다.
    public static func split(_ name: String, hasExtension: Bool = true) -> (base: String, ext: String?) {
        guard hasExtension, let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, nil) }
        let ext = String(name[name.index(after: dot)...])
        guard !ext.isEmpty, !ext.contains(" ") else { return (name, nil) }
        return (String(name[..<dot]), ext)
    }

    static func join(_ base: String, _ ext: String?) -> String {
        guard let ext else { return base }
        return "\(base).\(ext)"
    }

    // MARK: - 규칙

    /// 복제: "이름 복사본.확장자", "이름 복사본 2.확장자", …
    /// 이미 "복사본"이 붙은 항목을 복제해도 "복사본 복사본"이 되지 않게 꼬리를 떼고 센다.
    public static func duplicateName(for name: String, hasExtension: Bool = true, isTaken: (String) -> Bool) -> String {
        let (base, ext) = split(name, hasExtension: hasExtension)
        let root = strippingSuffix(duplicateSuffix, from: base)
        return firstFree(isTaken) { index in
            let numbered = index == 1 ? "\(root) \(duplicateSuffix)" : "\(root) \(duplicateSuffix) \(index)"
            return join(numbered, ext)
        }
    }

    /// 둘 다 유지: "이름 2.확장자", "이름 3.확장자", …  이름이 이미 " 숫자"로 끝나면 그 다음 숫자부터 센다.
    public static func keepBothName(for name: String, hasExtension: Bool = true, isTaken: (String) -> Bool) -> String {
        let (base, ext) = split(name, hasExtension: hasExtension)
        var root = base
        var start = 2
        if let (prefix, number) = trailingNumber(base), number >= 2 {
            root = prefix
            start = number + 1
        }
        return firstFree(isTaken, from: start) { join("\(root) \($0)", ext) }
    }

    /// 새 폴더: "무제 폴더", "무제 폴더 2", …
    public static func newFolderName(isTaken: (String) -> Bool) -> String {
        firstFree(isTaken) { $0 == 1 ? untitledFolder : "\(untitledFolder) \($0)" }
    }

    /// 가상본: 확장자를 포함한 전체 이름 뒤에 붙인다. "보고서.pdf 가상본", "보고서.pdf 가상본 2", …
    public static func aliasName(for name: String, isTaken: (String) -> Bool) -> String {
        firstFree(isTaken) { $0 == 1 ? "\(name) \(aliasSuffix)" : "\(name) \(aliasSuffix) \($0)" }
    }

    /// 압축: 항목 하나면 "이름.zip"(파일 확장자 유지: "a.txt.zip"), 여럿이면 "아카이브.zip".
    /// 겹치면 "이름 2.zip"처럼 센다.
    public static func archiveName(for names: [String], isTaken: (String) -> Bool) -> String {
        let base = names.count == 1 ? names[0] : multipleArchiveBase
        return firstFree(isTaken) { $0 == 1 ? "\(base).zip" : "\(base) \($0).zip" }
    }

    // MARK: - URL 편의

    /// `folder` 안에 없는 이름인지로 판정한다.
    static func takenChecker(in folder: URL) -> (String) -> Bool {
        { FileSystemPrimitives.exists(folder.appendingPathComponent($0)) }
    }

    /// 일반 폴더는 확장자가 없는 것으로 본다. 패키지(.app 등)와 파일은 확장자를 지킨다.
    static func hasExtension(_ url: URL) -> Bool {
        !FileSystemPrimitives.isDirectory(url) || FileSystemPrimitives.isPackage(url)
    }

    // MARK: - 내부

    private static func firstFree(_ isTaken: (String) -> Bool, from start: Int = 1, make: (Int) -> String) -> String {
        var index = start
        while true {
            let candidate = make(index)
            if !isTaken(candidate) { return candidate }
            index += 1
        }
    }

    /// "a 복사본", "a 복사본 3" → "a". 꼬리가 없으면 그대로.
    private static func strippingSuffix(_ suffix: String, from base: String) -> String {
        var trimmed = base
        if let (prefix, _) = trailingNumber(trimmed), prefix.hasSuffix(" \(suffix)") {
            trimmed = prefix
        }
        if trimmed.hasSuffix(" \(suffix)") {
            let root = String(trimmed.dropLast(suffix.count + 1))
            if !root.isEmpty { return root }
        }
        return base
    }

    /// "a 12" → ("a", 12). 숫자 앞에 공백이 있어야 한다.
    private static func trailingNumber(_ base: String) -> (String, Int)? {
        guard let space = base.lastIndex(of: " "), space != base.startIndex else { return nil }
        let digits = base[base.index(after: space)...]
        guard !digits.isEmpty, digits.count <= 9, digits.allSatisfy(\.isASCIIDigit), let number = Int(digits) else {
            return nil
        }
        return (String(base[..<space]), number)
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
