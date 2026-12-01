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
            let tail = index == 1 ? " \(duplicateSuffix)" : " \(duplicateSuffix) \(index)"
            return fitted(root, tail, ext)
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
        return firstFree(isTaken, from: start) { fitted(root, " \($0)", ext) }
    }

    /// 새 폴더: "무제 폴더", "무제 폴더 2", …
    public static func newFolderName(isTaken: (String) -> Bool) -> String {
        firstFree(isTaken) { $0 == 1 ? untitledFolder : "\(untitledFolder) \($0)" }
    }

    /// 가상본: 확장자를 포함한 전체 이름 뒤에 붙인다. "보고서.pdf 가상본", "보고서.pdf 가상본 2", …
    public static func aliasName(for name: String, isTaken: (String) -> Bool) -> String {
        // 한도에 걸려 줄일 때도 확장자(".pdf")는 꼬리 앞에 남긴다.
        let (base, ext) = split(name)
        let kept = ext.map { ".\($0)" } ?? ""
        return firstFree(isTaken) { fitted(base, kept + ($0 == 1 ? " \(aliasSuffix)" : " \(aliasSuffix) \($0)"), nil) }
    }

    /// 압축: 항목 하나면 "이름.zip"(파일 확장자 유지: "a.txt.zip"), 여럿이면 "아카이브.zip".
    /// 겹치면 "이름 2.zip"처럼 센다.
    public static func archiveName(for names: [String], isTaken: (String) -> Bool) -> String {
        let base = names.count == 1 ? names[0] : multipleArchiveBase
        return firstFree(isTaken) { fitted(base, $0 == 1 ? "" : " \($0)", "zip") }
    }

    // MARK: - 이름 길이

    /// 이름 길이 한도. APFS와 HFS+는 분해(NFD)한 UTF-16 단위로 255까지 받는다.
    static let maxNameLength = 255

    /// 파일 시스템이 재는 이름 길이: 분해(NFD)한 UTF-16 단위 수. UTF-8 바이트 수와 다르다
    /// (한글 완성형 "가"는 3바이트지만 2단위, 국기 이모지는 8바이트지만 4단위).
    static func fileSystemLength(_ name: String) -> Int {
        name.decomposedStringWithCanonicalMapping.utf16.count
    }

    /// `name`의 앞부분 중 길이가 `limit` 안에 드는 가장 긴 것. 글자(문자소) 중간에서 자르지 않는다.
    static func prefix(_ name: String, fitting limit: Int) -> String {
        var result = ""
        var length = 0
        for character in name {
            let width = fileSystemLength(String(character))
            if length + width > limit { break }
            length += width
            result.append(character)
        }
        return result
    }

    /// 본체 + 꼬리(+ 확장자). 한도를 넘으면 Finder처럼 꼬리와 확장자는 두고 본체 끝을 줄인다.
    /// 한도에 걸린 이름에 " 복사본"·" 2"를 붙이다 이름이 너무 길어 작업이 실패하지 않게 하기 위해서다.
    private static func fitted(_ base: String, _ tail: String, _ ext: String?) -> String {
        let full = join(base + tail, ext)
        guard fileSystemLength(full) > maxNameLength else { return full }
        let room = max(0, maxNameLength - fileSystemLength(join(tail, ext)))
        return join(prefix(base, fitting: room) + tail, ext)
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
