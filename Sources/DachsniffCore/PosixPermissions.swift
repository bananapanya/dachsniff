import Foundation

/// 정보 가져오기 창의 "공유 및 권한" 한 줄에 해당하는 접근 수준.
public enum FileAccess: Equatable, CaseIterable {
    case readWrite
    case readOnly
    /// 폴더의 "쓰기 전용(드롭 상자)".
    case writeOnly
    case none

    public var title: String {
        switch self {
        case .readWrite: return "읽기 및 쓰기"
        case .readOnly: return "읽기 전용"
        case .writeOnly: return "쓰기 전용(드롭 상자)"
        case .none: return "접근 불가"
        }
    }
}

public enum PermissionClass: Equatable, CaseIterable {
    case owner, group, others

    /// 해당 클래스의 rwx 비트 중 r(읽기) 위치.
    fileprivate var readBit: UInt16 {
        switch self {
        case .owner: return 0o400
        case .group: return 0o040
        case .others: return 0o004
        }
    }

    fileprivate var writeBit: UInt16 { readBit >> 1 }
    fileprivate var executeBit: UInt16 { readBit >> 2 }
    fileprivate var allBits: UInt16 { readBit | writeBit | executeBit }
}

/// POSIX 권한 비트(하위 9비트)를 소유자/그룹/기타별 접근 수준으로 바꾸고 되돌린다.
public struct PosixPermissions: Equatable {
    /// 하위 12비트(setuid/setgid/sticky 포함). 그 위의 파일 종류 비트는 버린다.
    public let mode: UInt16

    public init(mode: UInt16) {
        self.mode = mode & 0o7777
    }

    public func access(for permissionClass: PermissionClass) -> FileAccess {
        let canRead = mode & permissionClass.readBit != 0
        let canWrite = mode & permissionClass.writeBit != 0
        switch (canRead, canWrite) {
        case (true, true): return .readWrite
        case (true, false): return .readOnly
        case (false, true): return .writeOnly
        case (false, false): return .none
        }
    }

    /// 한 클래스의 접근 수준만 바꾼 새 권한.
    ///
    /// 폴더는 들어가려면 실행 비트가 필요하므로 접근 가능하면 켜고 `.none`이면 끈다.
    /// 파일은 기존 실행 비트를 그대로 둔다(스크립트의 실행 권한을 지우지 않기 위해).
    public func setting(_ access: FileAccess, for permissionClass: PermissionClass, isDirectory: Bool) -> PosixPermissions {
        var bits = mode & ~permissionClass.allBits
        let keptExecute = mode & permissionClass.executeBit
        switch access {
        case .readWrite:
            bits |= permissionClass.readBit | permissionClass.writeBit
            bits |= isDirectory ? permissionClass.executeBit : keptExecute
        case .readOnly:
            bits |= permissionClass.readBit
            bits |= isDirectory ? permissionClass.executeBit : keptExecute
        case .writeOnly:
            bits |= permissionClass.writeBit
            bits |= isDirectory ? permissionClass.executeBit : keptExecute
        case .none:
            bits |= isDirectory ? 0 : keptExecute
        }
        return PosixPermissions(mode: bits)
    }
}
