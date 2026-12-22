import CoreServices
import Foundation

/// FSEvents 이벤트 플래그. `kFSEventStreamEventFlag*`와 값이 같다.
public struct FileEventFlags: OptionSet, Hashable, CustomStringConvertible {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    private init(_ flag: Int) {
        rawValue = UInt32(truncatingIfNeeded: flag)
    }

    // MARK: - 스트림 상태

    /// 이 경로 아래를 다시 훑어야 한다. 이벤트가 합쳐졌거나 버려졌다는 뜻이다.
    public static let mustScanSubDirs = FileEventFlags(kFSEventStreamEventFlagMustScanSubDirs)
    public static let userDropped = FileEventFlags(kFSEventStreamEventFlagUserDropped)
    public static let kernelDropped = FileEventFlags(kFSEventStreamEventFlagKernelDropped)
    /// 이벤트 ID가 한 바퀴 돌았다. 저장한 ID를 더 믿을 수 없다.
    public static let eventIdsWrapped = FileEventFlags(kFSEventStreamEventFlagEventIdsWrapped)
    /// 과거 이벤트 재생이 끝났다. 경로는 의미가 없다.
    public static let historyDone = FileEventFlags(kFSEventStreamEventFlagHistoryDone)
    /// 감시 루트 자체(또는 그 상위)가 옮겨지거나 지워졌다.
    public static let rootChanged = FileEventFlags(kFSEventStreamEventFlagRootChanged)
    public static let mount = FileEventFlags(kFSEventStreamEventFlagMount)
    public static let unmount = FileEventFlags(kFSEventStreamEventFlagUnmount)

    /// 경로 아래를 다시 훑어야 하는 플래그 묶음.
    static let rescans: FileEventFlags = [.mustScanSubDirs, .userDropped, .kernelDropped]

    /// 항목의 변경이 아니라 스트림과 볼륨의 상태를 알리는 플래그 묶음. 다시 훑기로 대신할 수 없다.
    static let streamNotices: FileEventFlags = [.historyDone, .rootChanged, .mount, .unmount, .eventIdsWrapped]

    // MARK: - 항목 변경

    public static let created = FileEventFlags(kFSEventStreamEventFlagItemCreated)
    public static let removed = FileEventFlags(kFSEventStreamEventFlagItemRemoved)
    public static let inodeMetaModified = FileEventFlags(kFSEventStreamEventFlagItemInodeMetaMod)
    public static let renamed = FileEventFlags(kFSEventStreamEventFlagItemRenamed)
    public static let modified = FileEventFlags(kFSEventStreamEventFlagItemModified)
    public static let finderInfoModified = FileEventFlags(kFSEventStreamEventFlagItemFinderInfoMod)
    public static let ownerChanged = FileEventFlags(kFSEventStreamEventFlagItemChangeOwner)
    public static let xattrModified = FileEventFlags(kFSEventStreamEventFlagItemXattrMod)
    public static let cloned = FileEventFlags(kFSEventStreamEventFlagItemCloned)
    /// `ignoreSelf`가 꺼져 있을 때 이 프로세스가 만든 변경.
    public static let ownEvent = FileEventFlags(kFSEventStreamEventFlagOwnEvent)

    // MARK: - 항목 종류

    public static let isFile = FileEventFlags(kFSEventStreamEventFlagItemIsFile)
    public static let isDirectory = FileEventFlags(kFSEventStreamEventFlagItemIsDir)
    public static let isSymlink = FileEventFlags(kFSEventStreamEventFlagItemIsSymlink)
    public static let isHardlink = FileEventFlags(kFSEventStreamEventFlagItemIsHardlink)

    /// 항목 이름·존재·내용이 바뀌었을 수 있는 플래그 묶음.
    public static let itemChanges: FileEventFlags = [
        .created, .removed, .renamed, .modified, .inodeMetaModified, .finderInfoModified,
        .ownerChanged, .xattrModified, .cloned,
    ]

    public var description: String {
        let names: [(FileEventFlags, String)] = [
            (.created, "created"), (.removed, "removed"), (.renamed, "renamed"), (.modified, "modified"),
            (.inodeMetaModified, "inodeMeta"), (.isFile, "file"), (.isDirectory, "dir"),
            (.isSymlink, "symlink"), (.mustScanSubDirs, "mustScanSubDirs"), (.rootChanged, "rootChanged"),
            (.historyDone, "historyDone"), (.eventIdsWrapped, "idsWrapped"), (.mount, "mount"),
            (.unmount, "unmount"), (.ownEvent, "own"),
        ]
        return "[" + names.filter { contains($0.0) }.map(\.1).joined(separator: ",") + "]"
    }
}

/// FSEvents 이벤트 하나. 경로는 디스크에 저장된 형태 그대로다(심볼릭 링크가 풀린 실제 경로, NFD일 수 있음).
public struct FileEvent: Equatable, CustomStringConvertible {
    public let path: String
    public let flags: FileEventFlags
    public let id: UInt64
    /// 항목의 inode. 이름 변경의 옛 경로와 새 경로를 짝짓는 데 쓴다. 알 수 없으면 nil.
    public let inode: UInt64?

    public init(path: String, flags: FileEventFlags, id: UInt64, inode: UInt64? = nil) {
        self.path = path
        self.flags = flags
        self.id = id
        self.inode = inode
    }

    public var description: String {
        "#\(id) \(path) \(flags)"
    }
}
