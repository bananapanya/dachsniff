import Foundation

/// 볼륨을 꺼낼 수 있는지 판단한다.
public enum VolumeEjectPolicy {
    /// 시스템·시동 볼륨이 아닌 마운트 지점이고, 꺼낼 수 있거나 분리 가능하거나 네트워크 볼륨이면 true.
    public static func isEjectable(
        path: String,
        isMountPoint: Bool,
        isRootFileSystem: Bool,
        isEjectable: Bool,
        isRemovable: Bool,
        isLocal: Bool
    ) -> Bool {
        guard isMountPoint, !isRootFileSystem, path != "/" else { return false }
        if path.hasPrefix("/System/Volumes/") || path == "/dev" { return false }
        return isEjectable || isRemovable || !isLocal
    }

    /// `url`이 꺼낼 수 있는 볼륨의 루트(마운트 지점)인지. 볼륨 안의 폴더나 파일이면 false.
    /// 네트워크 볼륨이 느리면 오래 걸릴 수 있으니 메인 스레드 밖에서 부르는 편이 낫다.
    public static func isEjectableVolumeRoot(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let resolved = url.resolvingSymlinksInPath()
        let keys: Set<URLResourceKey> = [
            .volumeURLKey, .volumeIsRootFileSystemKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsLocalKey,
        ]
        guard let values = try? resolved.resourceValues(forKeys: keys),
              let volume = values.volume else { return false }
        return isEjectable(
            path: resolved.path,
            isMountPoint: volume.resolvingSymlinksInPath().path == resolved.path,
            isRootFileSystem: values.volumeIsRootFileSystem ?? false,
            isEjectable: values.volumeIsEjectable ?? false,
            isRemovable: values.volumeIsRemovable ?? false,
            isLocal: values.volumeIsLocal ?? true
        )
    }
}

/// 볼륨을 꺼내지 못한 이유.
public struct VolumeEjectError: Error, Equatable {
    /// 사용 중이라 꺼내지 못했는지.
    public let isBusy: Bool
    /// 막고 있는 프로세스 ID. 알 수 없으면 nil.
    public let blockingProcessID: Int32?
    /// 사용자에게 보이는 설명.
    public let message: String

    public init(isBusy: Bool, blockingProcessID: Int32? = nil, message: String) {
        self.isBusy = isBusy
        self.blockingProcessID = blockingProcessID
        self.message = message
    }

    /// 꺼낼 수 없는 볼륨일 때.
    public static func notEjectable(volumeName: String) -> VolumeEjectError {
        VolumeEjectError(isBusy: false, message: "\"\(volumeName)\" 볼륨은 꺼낼 수 없습니다.")
    }

    /// `FileManager.unmountVolume`이 준 오류를 설명으로 바꾼다.
    /// - Parameter processName: 막고 있는 프로세스 ID로 앱 이름을 찾는 함수(AppKit이 필요해 호출한 쪽이 준다).
    public init(error: Error, volumeName: String, processName: (Int32) -> String? = { _ in nil }) {
        let nsError = error as NSError
        let pid = (nsError.userInfo[NSFileManagerUnmountDissentingProcessIdentifierErrorKey] as? NSNumber)?.int32Value
        let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        let isBusy = (nsError.domain == NSCocoaErrorDomain && nsError.code == CocoaError.fileManagerUnmountBusy.rawValue)
            || (underlying?.domain == NSPOSIXErrorDomain && underlying?.code == Int(EBUSY))
            || (nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(EBUSY))

        let text: String
        if isBusy {
            var reason = "\"\(volumeName)\" 볼륨을 사용 중이어서 꺼낼 수 없습니다."
            if let pid, let name = processName(pid) { reason += " \(name) 앱이 사용하고 있습니다." }
            text = reason + " 열려 있는 파일과 앱을 닫고 다시 시도하세요."
        } else {
            text = "\"\(volumeName)\" 볼륨을 꺼내지 못했습니다. \(nsError.localizedDescription)"
        }
        self.init(isBusy: isBusy, blockingProcessID: pid, message: text)
    }
}
