import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct PosixPermissionsTests {
    @Test func mapsEachClassToAccessLevel() {
        let permissions = PosixPermissions(mode: 0o640)

        #expect(permissions.access(for: .owner) == .readWrite)
        #expect(permissions.access(for: .group) == .readOnly)
        #expect(permissions.access(for: .others) == FileAccess.none)
    }

    @Test func writeOnlyIsDropBox() {
        let permissions = PosixPermissions(mode: 0o722)

        #expect(permissions.access(for: .group) == .writeOnly)
        #expect(FileAccess.writeOnly.title == "쓰기 전용(드롭 상자)")
    }

    @Test func executeOnlyCountsAsNoAccess() {
        #expect(PosixPermissions(mode: 0o711).access(for: .group) == FileAccess.none)
    }

    @Test func ignoresFileTypeBits() {
        #expect(PosixPermissions(mode: 0o100644).mode == 0o644)
    }

    @Test func titlesAreKorean() {
        #expect(FileAccess.readWrite.title == "읽기 및 쓰기")
        #expect(FileAccess.readOnly.title == "읽기 전용")
        #expect(FileAccess.none.title == "접근 불가")
    }

    @Test func settingFileAccessKeepsExecuteBit() {
        let script = PosixPermissions(mode: 0o755)

        #expect(script.setting(.readOnly, for: .others, isDirectory: false).mode == 0o755)
        #expect(script.setting(.none, for: .others, isDirectory: false).mode == 0o751)
        #expect(script.setting(.readWrite, for: .group, isDirectory: false).mode == 0o775)
    }

    @Test func settingDirectoryAccessManagesExecuteBit() {
        let folder = PosixPermissions(mode: 0o755)

        #expect(folder.setting(.none, for: .others, isDirectory: true).mode == 0o750)
        #expect(folder.setting(.readWrite, for: .group, isDirectory: true).mode == 0o775)
        #expect(PosixPermissions(mode: 0o700).setting(.readOnly, for: .others, isDirectory: true).mode == 0o705)
    }

    @Test func settingOnlyChangesTheChosenClass() {
        let result = PosixPermissions(mode: 0o644).setting(.none, for: .group, isDirectory: false)

        #expect(result.access(for: .owner) == .readWrite)
        #expect(result.access(for: .group) == FileAccess.none)
        #expect(result.access(for: .others) == .readOnly)
    }

    @Test func settingRoundTripsThroughAccess() {
        for access in FileAccess.allCases {
            for permissionClass in PermissionClass.allCases {
                for isDirectory in [true, false] {
                    let result = PosixPermissions(mode: 0o000).setting(access, for: permissionClass, isDirectory: isDirectory)
                    #expect(result.access(for: permissionClass) == access)
                }
            }
        }
    }
}
