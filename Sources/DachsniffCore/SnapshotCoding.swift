import Foundation

/// 스냅샷 무결성 검사용 64비트 해시. 암호용이 아니다. 8바이트 단위로 섞어 수십 MB도 빠르게 끝낸다.
/// 쓰는 쪽과 읽는 쪽이 같은 구간 순서로 `update`를 불러야 같은 값이 나온다.
struct SnapshotHasher {
    private(set) var value: UInt64 = 0x243F_6A88_85A3_08D3

    mutating func update(_ buffer: UnsafeRawBufferPointer) {
        var state = value
        let words = buffer.count / 8
        if let base = buffer.baseAddress {
            for index in 0..<words {
                state = Self.mix(state, base.loadUnaligned(fromByteOffset: index * 8, as: UInt64.self))
            }
            var tail: UInt64 = 0
            for index in (words * 8)..<buffer.count {
                tail = tail << 8 | UInt64(buffer[index])
            }
            state = Self.mix(state, tail ^ UInt64(buffer.count) << 56)
        }
        value = Self.mix(state, UInt64(buffer.count))
    }

    @inline(__always)
    private static func mix(_ state: UInt64, _ word: UInt64) -> UInt64 {
        var mixed = (state ^ word) &* 0x9E37_79B9_7F4A_7C15
        mixed ^= mixed >> 29
        return mixed &* 0xBF58_476D_1CE4_E5B9
    }
}

/// 임시 파일에 구간을 차례로 쓰고 해시를 붙인다. `commit`에서 fsync 뒤 원래 이름으로 바꾼다(원자적 교체).
final class SnapshotWriter {
    private let destination: URL
    private let temporary: URL
    private let handle: FileHandle
    private var hasher = SnapshotHasher()

    init(destination: URL) throws {
        self.destination = destination
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(Self.temporaryPrefix(for: destination) + UUID().uuidString + Self.temporarySuffix)
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: temporary.path])
        }
        handle = try FileHandle(forWritingTo: temporary)
    }

    func write(_ buffer: UnsafeRawBufferPointer) throws {
        hasher.update(buffer)
        guard let base = buffer.baseAddress, buffer.count > 0 else { return }
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base), count: buffer.count, deallocator: .none)
        try handle.write(contentsOf: data)
    }

    func write<T>(array: [T]) throws {
        var count = UInt64(array.count)
        try withUnsafeBytes(of: &count) { try write($0) }
        try array.withUnsafeBytes { try write($0) }
    }

    func write(_ value: UInt64) throws {
        var value = value
        try withUnsafeBytes(of: &value) { try write($0) }
    }

    func commit() throws {
        var digest = hasher.value
        let data = withUnsafeBytes(of: &digest) { Data($0) }
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        guard rename(temporary.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    func abandon() {
        try? handle.close()
        try? FileManager.default.removeItem(at: temporary)
    }

    /// 저장하다 앱이 죽어 남은 임시 파일(하나가 수백 MB일 수 있다)을 지운다. 저장을 시작하기 전에 부른다.
    static func removeLeftovers(for destination: URL) {
        let folder = destination.deletingLastPathComponent()
        let prefix = temporaryPrefix(for: destination)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(temporarySuffix) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static let temporarySuffix = ".tmp"

    private static func temporaryPrefix(for destination: URL) -> String {
        ".\(destination.lastPathComponent)."
    }
}

/// 메모리에 매핑한 스냅샷을 앞에서부터 읽는다. 읽은 구간은 해시에 넣는다.
struct SnapshotReader {
    let data: Data
    private(set) var offset = 0
    private(set) var hasher = SnapshotHasher()

    init(data: Data) {
        self.data = data
    }

    var remaining: Int { data.count - offset }

    mutating func readUInt64() throws -> UInt64 {
        let range = try take(8)
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: range.lowerBound, as: UInt64.self) }
    }

    mutating func readBytes(_ count: Int) throws -> Data {
        data.subdata(in: try take(count))
    }

    mutating func readArray<T>(of type: T.Type, maxCount: Int) throws -> [T] {
        let count = try readUInt64()
        guard count <= UInt64(maxCount) else { throw IndexSnapshotError.malformed }
        let byteCount = Int(count) * MemoryLayout<T>.stride
        let range = try take(byteCount)
        return [T](unsafeUninitializedCapacity: Int(count)) { buffer, initialized in
            if byteCount > 0 {
                data.withUnsafeBytes { source in
                    UnsafeMutableRawPointer(buffer.baseAddress!)
                        .copyMemory(from: source.baseAddress! + range.lowerBound, byteCount: byteCount)
                }
            }
            initialized = Int(count)
        }
    }

    /// 끝의 해시를 읽어(해시에는 넣지 않는다) 지금까지 읽은 내용과 비교한다.
    mutating func verifyDigest() throws {
        guard remaining == 8 else { throw remaining < 8 ? IndexSnapshotError.truncated : IndexSnapshotError.malformed }
        let stored = data.subdata(in: offset..<offset + 8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
        offset += 8
        guard stored == hasher.value else { throw IndexSnapshotError.checksumMismatch }
    }

    private mutating func take(_ count: Int) throws -> Range<Int> {
        guard count >= 0, remaining - 8 >= count else { throw IndexSnapshotError.truncated }
        let range = offset..<offset + count
        offset += count
        data.withUnsafeBytes { hasher.update(UnsafeRawBufferPointer(rebasing: $0[range])) }
        return range
    }
}
