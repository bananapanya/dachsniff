import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct FinderNamingTests {
    private func taken(_ names: Set<String>) -> (String) -> Bool {
        { names.contains($0) }
    }

    // MARK: - 복제

    @Test func duplicateKeepsExtension() {
        #expect(FinderNaming.duplicateName(for: "보고서.pdf", isTaken: taken([])) == "보고서 복사본.pdf")
    }

    @Test func duplicateCountsFromTwo() {
        let existing: Set = ["보고서 복사본.pdf", "보고서 복사본 2.pdf"]
        #expect(FinderNaming.duplicateName(for: "보고서.pdf", isTaken: taken(existing)) == "보고서 복사본 3.pdf")
    }

    @Test func duplicateOfCopyDoesNotStackSuffix() {
        let existing: Set = ["a 복사본.txt"]
        #expect(FinderNaming.duplicateName(for: "a 복사본.txt", isTaken: taken(existing)) == "a 복사본 2.txt")
        #expect(FinderNaming.duplicateName(for: "a 복사본 2.txt", isTaken: taken(["a 복사본.txt", "a 복사본 2.txt"]))
            == "a 복사본 3.txt")
    }

    @Test func duplicateFolderIgnoresDots() {
        #expect(FinderNaming.duplicateName(for: "v1.2", hasExtension: false, isTaken: taken([])) == "v1.2 복사본")
    }

    // MARK: - 둘 다 유지

    @Test func keepBothNumbersBeforeExtension() {
        #expect(FinderNaming.keepBothName(for: "a.txt", isTaken: taken(["a.txt"])) == "a 2.txt")
        #expect(FinderNaming.keepBothName(for: "a.txt", isTaken: taken(["a.txt", "a 2.txt"])) == "a 3.txt")
    }

    @Test func keepBothContinuesExistingNumber() {
        #expect(FinderNaming.keepBothName(for: "a 2.txt", isTaken: taken(["a 2.txt"])) == "a 3.txt")
    }

    @Test func keepBothWithoutExtension() {
        #expect(FinderNaming.keepBothName(for: "폴더", hasExtension: false, isTaken: taken(["폴더"])) == "폴더 2")
    }

    // MARK: - 새 폴더, 가상본, 압축

    @Test func newFolderSequence() {
        #expect(FinderNaming.newFolderName(isTaken: taken([])) == "무제 폴더")
        #expect(FinderNaming.newFolderName(isTaken: taken(["무제 폴더"])) == "무제 폴더 2")
        #expect(FinderNaming.newFolderName(isTaken: taken(["무제 폴더", "무제 폴더 2"])) == "무제 폴더 3")
    }

    @Test func aliasKeepsFullName() {
        #expect(FinderNaming.aliasName(for: "a.txt", isTaken: taken([])) == "a.txt 가상본")
        #expect(FinderNaming.aliasName(for: "a.txt", isTaken: taken(["a.txt 가상본"])) == "a.txt 가상본 2")
    }

    @Test func archiveNames() {
        #expect(FinderNaming.archiveName(for: ["a.txt"], isTaken: taken([])) == "a.txt.zip")
        #expect(FinderNaming.archiveName(for: ["폴더"], isTaken: taken(["폴더.zip"])) == "폴더 2.zip")
        #expect(FinderNaming.archiveName(for: ["a", "b"], isTaken: taken([])) == "아카이브.zip")
        #expect(FinderNaming.archiveName(for: ["a", "b"], isTaken: taken(["아카이브.zip"])) == "아카이브 2.zip")
    }

    // MARK: - 이름 길이 한도

    @Test func fileSystemLengthCountsDecomposedUTF16() {
        #expect(FinderNaming.fileSystemLength("abc") == 3)
        #expect(FinderNaming.fileSystemLength("가") == 2)   // ᄀ + ᅡ
        #expect(FinderNaming.fileSystemLength("한") == 3)   // ᄒ + ᅡ + ᆫ
        #expect(FinderNaming.fileSystemLength("🇰🇷") == 4)
    }

    /// 한도까지 찬 이름에 꼬리를 붙이면 본체를 줄이고, 꼬리와 확장자는 지킨다.
    @Test func generatedNamesStayWithinTheLimit() {
        let long = String(repeating: "가", count: 125) + ".txt"  // 254단위
        let names = [
            FinderNaming.duplicateName(for: long, isTaken: taken([])),
            FinderNaming.duplicateName(for: long, isTaken: { !$0.hasSuffix("복사본 12.txt") }),
            FinderNaming.keepBothName(for: long, isTaken: taken([])),
            FinderNaming.aliasName(for: long, isTaken: taken([])),
            FinderNaming.archiveName(for: [long], isTaken: taken([])),
        ]
        #expect(names.allSatisfy { FinderNaming.fileSystemLength($0) <= FinderNaming.maxNameLength })
        #expect(names[0].hasSuffix("가 복사본.txt"))
        #expect(names[1].hasSuffix("가 복사본 12.txt"))
        #expect(names[2].hasSuffix("가 2.txt"))
        #expect(names[3].hasSuffix(".txt 가상본"))
        #expect(names[4].hasSuffix(".zip"))
    }

    /// 짧은 이름은 그대로다(잘라 내지 않는다).
    @Test func shortNamesAreNotTruncated() {
        #expect(FinderNaming.prefix("보고서", fitting: 60) == "보고서")
        #expect(FinderNaming.prefix(String(repeating: "🇰🇷", count: 20), fitting: 60) == String(repeating: "🇰🇷", count: 15))
    }

    @Test func splitRules() {
        #expect(FinderNaming.split(".zshrc").ext == nil)
        #expect(FinderNaming.split("a.tar.gz") == ("a.tar", "gz"))
        #expect(FinderNaming.split("a.b c").ext == nil)
        #expect(FinderNaming.split("noext").ext == nil)
    }
}

@Suite struct RenameValidatorTests {
    private func validate(_ name: String, current: String = "a.txt", taken: Set<String> = []) -> RenameValidation {
        RenameValidator.validate(name, currentName: current, hasExtension: true, isTaken: { taken.contains($0) })
    }

    @Test func rejectsInvalidNames() {
        #expect(validate("") == .invalid(.empty))
        #expect(validate("   ") == .invalid(.empty))
        #expect(validate("a/b.txt") == .invalid(.containsSlash))
        #expect(validate("a:b.txt") == .invalid(.containsColon))
        #expect(validate("..") == .invalid(.reserved))
        #expect(validate(String(repeating: "가", count: 100)) == .invalid(.tooLong))
        #expect(validate("b.txt", taken: ["b.txt"]) == .invalid(.alreadyExists("b.txt")))
    }

    @Test func unchangedName() {
        #expect(validate("a.txt") == .unchanged)
    }

    @Test func plainRenameHasNoWarnings() {
        #expect(validate("b.txt") == .valid(name: "b.txt", warnings: []))
        #expect(validate("b.TXT") == .valid(name: "b.TXT", warnings: []))
    }

    @Test func flagsLeadingDot() {
        #expect(validate(".b.txt") == .valid(name: ".b.txt", warnings: [.leadingDot]))
    }

    @Test func flagsExtensionChanges() {
        #expect(validate("a.md") == .valid(name: "a.md", warnings: [.extensionChanged(from: "txt", to: "md")]))
        #expect(validate("a") == .valid(name: "a", warnings: [.extensionChanged(from: "txt", to: nil)]))
        #expect(validate("a.txt", current: "a") == .valid(name: "a.txt", warnings: [.extensionChanged(from: nil, to: "txt")]))
    }

    @Test func foldersHaveNoExtensionWarning() {
        let result = RenameValidator.validate("v2.0", currentName: "v1", hasExtension: false, isTaken: { _ in false })
        #expect(result == .valid(name: "v2.0", warnings: []))
    }

    @Test func caseOnlyRenameOnDiskIsAllowed() throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("a.txt")

        #expect(RenameValidator.validate("A.txt", for: file) == .valid(name: "A.txt", warnings: []))
    }

    @Test func existingSiblingOnDiskIsRejected() throws {
        let sandbox = try FileOperationSandbox()
        let file = try sandbox.file("a.txt")
        try sandbox.file("b.txt")

        #expect(RenameValidator.validate("b.txt", for: file) == .invalid(.alreadyExists("b.txt")))
    }
}
