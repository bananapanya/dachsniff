import Foundation

/// 스냅샷과 함께 저장하는 정보. 다시 켤 때 이 이벤트 ID 이후만 재생한다.
public struct IndexSnapshotInfo: Codable, Equatable {
    public var lastEventID: UInt64
    /// 색인 루트(실제 경로).
    public var roots: [String]
    /// 루트별 FSEvents 데이터베이스 UUID. 바뀌면 저장한 이벤트 ID를 믿을 수 없다.
    public var eventDatabaseUUIDs: [String: String]
    public var savedAt: Date
    /// 색인 설정(제외 규칙 등)의 지문. 설정이 바뀌면 스냅샷을 버린다.
    public var configurationTag: String
    /// 저장할 때 아직 열리지 않던 폴더(개인정보 보호 동의 대기 등). 다음 시작 때 다시 읽어 본다.
    public var pendingDirectories: [String]
    /// 권한이 없어 읽지 못한 폴더 수와 그 일부. 다시 켠 뒤에도 전체 디스크 접근 안내를 이어 가려고 저장한다.
    public var permissionDeniedCount: Int
    public var deniedPaths: [String]
    /// 루트 전체를 마지막으로 훑은 때. `savedAt`은 저장할 때마다 새로워지므로 따로 둔다. 모르면 nil.
    public var lastFullScan: Date?

    public init(
        lastEventID: UInt64,
        roots: [String],
        eventDatabaseUUIDs: [String: String],
        savedAt: Date = Date(),
        configurationTag: String = "",
        pendingDirectories: [String] = [],
        permissionDeniedCount: Int = 0,
        deniedPaths: [String] = [],
        lastFullScan: Date? = nil
    ) {
        self.lastEventID = lastEventID
        self.roots = roots
        self.eventDatabaseUUIDs = eventDatabaseUUIDs
        self.savedAt = savedAt
        self.configurationTag = configurationTag
        self.pendingDirectories = pendingDirectories
        self.permissionDeniedCount = permissionDeniedCount
        self.deniedPaths = deniedPaths
        self.lastFullScan = lastFullScan
    }
}

public enum IndexSnapshotError: Error, Equatable {
    case notFound
    case badMagic
    case unsupportedVersion(UInt64)
    case truncated
    case checksumMismatch
    /// 해시는 맞지만 내용이 앞뒤가 맞지 않는다.
    case malformed
    case rootsMismatch
    case eventDatabaseChanged
    case configurationChanged
    /// 너무 오래돼 FSEvents 기록이 남아 있지 않을 수 있다.
    case stale
    /// 저장한 이벤트 ID가 시스템의 현재 ID보다 크다(이벤트 DB가 초기화됨).
    case eventIDAhead
}

/// 인덱스 스냅샷 파일. 형식: 매직 "FPIX", 버전, 정보(JSON), 저장소 배열들, 끝에 64비트 해시.
/// 바이트 순서는 이 기계 그대로다(다른 기계로 옮기지 않는다).
public enum IndexSnapshot {
    /// 2: 글자 종류 마스크(`charMask`) 추가. 3: 할당 크기(`allocated`) 추가.
    public static let currentVersion: UInt64 = 3
    private static let magic = Array("FPIX".utf8)
    private static let byteOrderMark: UInt64 = 0x0102_0304_0506_0708

    /// 지금 인덱스를 원자적으로 저장한다(임시 파일에 쓰고 이름을 바꾼다). 검색은 그동안에도 돈다.
    public static func save(_ index: FileIndex, info: IndexSnapshotInfo, to url: URL) throws {
        let infoData = try JSONEncoder().encode(info)
        let writer = try SnapshotWriter(destination: url)
        do {
            try index.read { store in
                try magic.withUnsafeBytes { try writer.write($0) }
                try writer.write(currentVersion)
                try writer.write(byteOrderMark)
                try writer.write(array: Array(infoData))
                try writer.write(UInt64(store.liveCount))
                try writer.write(UInt64(store.garbageBytes))
                try writer.write(array: store.parent)
                try writer.write(array: store.firstChild)
                try writer.write(array: store.nextSibling)
                try writer.write(array: store.nameOffset)
                try writer.write(array: store.nameLength)
                try writer.write(array: store.foldOffset)
                try writer.write(array: store.foldLength)
                try writer.write(array: store.size)
                try writer.write(array: store.allocated)
                try writer.write(array: store.modified)
                try writer.write(array: store.flags)
                try writer.write(array: store.depth)
                try writer.write(array: store.charMask)
                try writer.write(array: store.bytes)
                try writer.write(array: store.freeList)
                try writer.write(array: store.roots)
            }
            try writer.commit()
        } catch {
            writer.abandon()
            throw error
        }
    }

    /// 파일을 읽어 인덱스를 되살린다. 구조와 해시만 검사한다. 내용이 지금 상황에 맞는지는 `validate`로 본다.
    public static func load(from url: URL) throws -> (index: FileIndex, info: IndexSnapshotInfo) {
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .alwaysMapped)
        } catch {
            throw IndexSnapshotError.notFound
        }
        var reader = SnapshotReader(data: data)
        guard data.count >= magic.count + 8, try reader.readBytes(magic.count) == Data(magic) else {
            throw IndexSnapshotError.badMagic
        }
        let version = try reader.readUInt64()
        guard version == currentVersion else { throw IndexSnapshotError.unsupportedVersion(version) }
        guard try reader.readUInt64() == byteOrderMark else { throw IndexSnapshotError.malformed }

        let limit = data.count
        let infoBytes = try reader.readArray(of: UInt8.self, maxCount: limit)
        let store = IndexStore()
        // 해시는 끝까지 읽은 뒤에야 맞춰 보므로 여기서는 깨진 값일 수 있다.
        guard let liveCount = Int(exactly: try reader.readUInt64()),
              let garbageBytes = Int(exactly: try reader.readUInt64()) else { throw IndexSnapshotError.malformed }
        store.liveCount = liveCount
        store.garbageBytes = garbageBytes
        store.parent = try reader.readArray(of: UInt32.self, maxCount: limit)
        store.firstChild = try reader.readArray(of: UInt32.self, maxCount: limit)
        store.nextSibling = try reader.readArray(of: UInt32.self, maxCount: limit)
        store.nameOffset = try reader.readArray(of: UInt32.self, maxCount: limit)
        store.nameLength = try reader.readArray(of: UInt16.self, maxCount: limit)
        store.foldOffset = try reader.readArray(of: UInt32.self, maxCount: limit)
        store.foldLength = try reader.readArray(of: UInt16.self, maxCount: limit)
        store.size = try reader.readArray(of: Int64.self, maxCount: limit)
        store.allocated = try reader.readArray(of: Int64.self, maxCount: limit)
        store.modified = try reader.readArray(of: Int64.self, maxCount: limit)
        store.flags = try reader.readArray(of: UInt8.self, maxCount: limit)
        store.depth = try reader.readArray(of: UInt8.self, maxCount: limit)
        store.charMask = try reader.readArray(of: UInt32.self, maxCount: limit)
        store.bytes = try reader.readArray(of: UInt8.self, maxCount: limit)
        store.freeList = try reader.readArray(of: UInt32.self, maxCount: limit)
        store.roots = try reader.readArray(of: UInt32.self, maxCount: limit)
        try reader.verifyDigest()

        guard let info = try? JSONDecoder().decode(IndexSnapshotInfo.self, from: Data(infoBytes)),
              isConsistent(store), let totals = store.computeSubtreeTotals() else {
            throw IndexSnapshotError.malformed
        }
        store.subtreeAllocated = totals
        store.nextGrowth = store.slotCount
        return (FileIndex(store: store), info)
    }

    /// 저장된 정보가 지금 상황과 맞는지 본다. 맞지 않으면 호출자는 다시 색인한다.
    public static func validate(
        _ info: IndexSnapshotInfo,
        roots: [String],
        eventDatabaseUUIDs: [String: String],
        configurationTag: String = "",
        currentEventID: UInt64 = FileEventStream.currentEventID,
        maxAge: TimeInterval? = 30 * 24 * 3600,
        now: Date = Date()
    ) throws {
        guard info.roots == roots else { throw IndexSnapshotError.rootsMismatch }
        guard info.configurationTag == configurationTag else { throw IndexSnapshotError.configurationChanged }
        let databaseChanged = roots.contains {
            eventDatabaseUUIDs[$0] == nil || info.eventDatabaseUUIDs[$0] != eventDatabaseUUIDs[$0]
        }
        guard !databaseChanged else { throw IndexSnapshotError.eventDatabaseChanged }
        guard info.lastEventID <= currentEventID else { throw IndexSnapshotError.eventIDAhead }
        if let maxAge, now.timeIntervalSince(info.savedAt) > maxAge || info.savedAt > now.addingTimeInterval(60) {
            throw IndexSnapshotError.stale
        }
    }

    /// 배열 길이와 참조가 서로 맞는지. 해시가 맞아도 다른 버전의 버그로 깨졌을 수 있으므로 한 번 훑는다.
    private static func isConsistent(_ store: IndexStore) -> Bool {
        let count = store.flags.count
        let arrays = [
            store.parent.count, store.firstChild.count, store.nextSibling.count, store.nameOffset.count,
            store.nameLength.count, store.foldOffset.count, store.foldLength.count, store.size.count,
            store.allocated.count, store.modified.count, store.depth.count, store.charMask.count,
        ]
        guard arrays.allSatisfy({ $0 == count }), !store.bytes.isEmpty, count < Int(IndexStore.none) else { return false }
        let byteCount = store.bytes.count
        var live = 0
        for index in 0..<count where store.flags[index] & EntryFlags.live.rawValue != 0 {
            let parent = store.parent[index], child = store.firstChild[index], sibling = store.nextSibling[index]
            if (parent != IndexStore.none && Int(parent) >= count)
                || (child != IndexStore.none && Int(child) >= count)
                || (sibling != IndexStore.none && Int(sibling) >= count) {
                return false
            }
            if Int(store.nameOffset[index]) + Int(store.nameLength[index]) > byteCount
                || Int(store.foldOffset[index]) + Int(store.foldLength[index]) > byteCount {
                return false
            }
            if store.flags[index] & EntryFlags.root.rawValue == 0 { live += 1 }
        }
        return live == store.liveCount
            && store.roots.allSatisfy { Int($0) < count && store.entryFlags($0).contains(.root) }
            && store.freeList.allSatisfy { Int($0) < count && store.flags[Int($0)] == 0 }
    }
}
