import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct VolumeEjectTests {
    private func ejectable(
        _ path: String = "/Volumes/USB",
        mountPoint: Bool = true,
        root: Bool = false,
        ejectable: Bool = false,
        removable: Bool = false,
        local: Bool = true
    ) -> Bool {
        VolumeEjectPolicy.isEjectable(
            path: path, isMountPoint: mountPoint, isRootFileSystem: root,
            isEjectable: ejectable, isRemovable: removable, isLocal: local
        )
    }

    // MARK: - 정책

    @Test func externalAndNetworkVolumesAreEjectable() {
        #expect(ejectable(ejectable: true))
        #expect(ejectable(removable: true))
        #expect(ejectable("/Volumes/nas", local: false))
    }

    @Test func internalVolumesAreNot() {
        #expect(!ejectable("/Volumes/Macintosh HD"))
        #expect(!ejectable("/", root: true, ejectable: true))
        #expect(!ejectable("/System/Volumes/Data", ejectable: true))
    }

    @Test func foldersInsideVolumeAreNot() {
        #expect(!ejectable("/Volumes/USB/Documents", mountPoint: false, ejectable: true))
    }

    // MARK: - 실제 파일 시스템(읽기만 한다)

    @Test func rootAndPlainFoldersAreNotEjectableVolumeRoots() {
        #expect(!VolumeEjectPolicy.isEjectableVolumeRoot(URL(fileURLWithPath: "/")))
        #expect(!VolumeEjectPolicy.isEjectableVolumeRoot(FileManager.default.temporaryDirectory))
        #expect(!VolumeEjectPolicy.isEjectableVolumeRoot(URL(fileURLWithPath: "/nonexistent/finderplus")))
        #expect(!VolumeEjectPolicy.isEjectableVolumeRoot(URL(string: "smb://nas/share")!))
    }

    // MARK: - 오류 설명

    @Test func busyErrorMentionsVolumeAndHowToFix() {
        let error = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileManagerUnmountBusy.rawValue)
        let result = VolumeEjectError(error: error, volumeName: "USB")
        #expect(result.isBusy)
        #expect(result.message.contains("\"USB\""))
        #expect(result.message.contains("사용 중"))
    }

    @Test func busyErrorNamesBlockingProcess() {
        let error = NSError(
            domain: NSCocoaErrorDomain,
            code: CocoaError.fileManagerUnmountBusy.rawValue,
            userInfo: [NSFileManagerUnmountDissentingProcessIdentifierErrorKey: NSNumber(value: 4242)]
        )
        let result = VolumeEjectError(error: error, volumeName: "USB") { $0 == 4242 ? "미리보기" : nil }
        #expect(result.blockingProcessID == 4242)
        #expect(result.message.contains("미리보기 앱이 사용하고 있습니다"))
    }

    @Test func posixBusyUnderlyingErrorCountsAsBusy() {
        let underlying = NSError(domain: NSPOSIXErrorDomain, code: Int(EBUSY))
        let error = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileManagerUnmountUnknown.rawValue,
                            userInfo: [NSUnderlyingErrorKey: underlying])
        #expect(VolumeEjectError(error: error, volumeName: "USB").isBusy)
    }

    @Test func otherErrorsAreNotBusyAndKeepSystemDescription() {
        let error = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileManagerUnmountUnknown.rawValue,
                            userInfo: [NSLocalizedDescriptionKey: "알 수 없는 문제"])
        let result = VolumeEjectError(error: error, volumeName: "USB")
        #expect(!result.isBusy)
        #expect(result.message.contains("꺼내지 못했습니다"))
        #expect(result.message.contains("알 수 없는 문제"))
    }

    @Test func notEjectableMessage() {
        #expect(VolumeEjectError.notEjectable(volumeName: "Macintosh HD").message.contains("꺼낼 수 없습니다"))
    }
}
