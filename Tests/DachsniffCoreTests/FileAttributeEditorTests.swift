import Testing
import Foundation
@testable import DachsniffCore

@Suite final class FileAttributeEditorTests {
    private let tree: SystemTempTree
    private let editor = FileAttributeEditor()
    private let loader = FileInfoLoader()

    init() throws {
        tree = try SystemTempTree()
    }

    @Test func lockRoundTrip() throws {
        let url = try tree.file("a.txt")

        try editor.setLocked(true, at: url)
        #expect(try loader.load(url).isLocked)

        try editor.setLocked(false, at: url)
        #expect(try !loader.load(url).isLocked)
    }

    @Test func hiddenRoundTrip() throws {
        let url = try tree.file("a.txt")

        try editor.setHidden(true, at: url)
        #expect(try loader.load(url).isHidden)

        try editor.setHidden(false, at: url)
        #expect(try !loader.load(url).isHidden)
    }

    @Test func extensionVisibilityRoundTrip() throws {
        let url = try tree.file("a.txt")

        try editor.setExtensionHidden(true, at: url)
        #expect(try loader.load(url).isExtensionHidden)

        try editor.setExtensionHidden(false, at: url)
        #expect(try !loader.load(url).isExtensionHidden)
    }

    @Test func permissionsRoundTrip() throws {
        let url = try tree.file("a.txt")

        try editor.setPermissions(PosixPermissions(mode: 0o600), at: url)

        #expect(try loader.load(url).permissions == PosixPermissions(mode: 0o600))
    }

    @Test func lockedFileRejectsPermissionChangeWithPermissionError() throws {
        let url = try tree.file("a.txt")
        try editor.setLocked(true, at: url)

        let error = try #require(catching { try editor.setPermissions(PosixPermissions(mode: 0o600), at: url) })

        #expect(error.reason == .permissionDenied)
        #expect(error.errorDescription?.contains("권한이 없습니다") == true)
    }

    @Test func commentRoundTripAndClear() throws {
        guard tree.supportsExtendedAttributes() else { return }
        let url = try tree.file("a.txt")

        try editor.setComment("첫 메모", at: url)
        #expect(try loader.load(url).comment == "첫 메모")

        try editor.setComment("", at: url)
        #expect(try loader.load(url).comment == nil)
    }

    @Test func missingItemGivesPresentableKoreanError() throws {
        let missing = tree.root.appendingPathComponent("gone.txt")

        let error = try #require(catching { try editor.setLocked(true, at: missing) })

        #expect(error.reason == .notFound)
        #expect(error.errorDescription == "“gone.txt” 항목의 잠금 설정을 변경하지 못했습니다. 항목을 찾을 수 없습니다.")
        #expect(error.localizedDescription == error.errorDescription)
    }

    @Test func permissionChangeOnMissingItemFails() throws {
        let missing = tree.root.appendingPathComponent("gone.txt")

        let error = try #require(catching { try editor.setPermissions(PosixPermissions(mode: 0o644), at: missing) })

        #expect(error.action == "권한을 변경하지")
        #expect(error.reason == .notFound)
    }

    @Test func permissionsOfLinkDoNotReachItsTarget() throws {
        let target = try tree.file("비밀.txt")
        try editor.setPermissions(PosixPermissions(mode: 0o600), at: target)
        let link = tree.root.appendingPathComponent("링크")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        try editor.setPermissions(PosixPermissions(mode: 0o751), at: link)

        #expect(try loader.load(target).permissions == PosixPermissions(mode: 0o600))
        #expect(try loader.load(link).permissions == PosixPermissions(mode: 0o751))
    }

    @Test func errorReasonMapping() {
        func reason(_ code: POSIXErrorCode) -> FileAttributeError.Reason {
            FileAttributeError.reason(for: POSIXError(code))
        }

        #expect(reason(.EACCES) == .permissionDenied)
        #expect(reason(.EPERM) == .permissionDenied)
        #expect(reason(.EROFS) == .readOnlyVolume)
        #expect(reason(.ENOTSUP) == .unsupported)
        #expect(reason(.ENOENT) == .notFound)
        #expect(FileAttributeError.reason(for: CocoaError(.fileWriteVolumeReadOnly)) == .readOnlyVolume)
        #expect(FileAttributeError.reason(for: CocoaError(.fileWriteNoPermission)) == .permissionDenied)
    }

    private func catching(_ work: () throws -> Void) -> FileAttributeError? {
        do { try work() } catch { return error as? FileAttributeError }
        return nil
    }
}
