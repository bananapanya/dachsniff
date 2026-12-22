import Foundation

/// 어느 하루의 폴더 크기. 두 기록을 견주면(`FolderSizeChangeReport`) 그사이 어느 폴더가 커졌는지 알 수 있다.
///
/// - 크기는 디스크에서 차지하는 크기의 합이다(`FolderSizeTable`과 같은 값).
/// - `minimumSize`보다 작거나 `maximumDepth`보다 깊은 폴더는 담지 않는다. 그 몫은 담긴 상위 폴더의 크기에 들어 있다.
/// - 외장·네트워크 볼륨은 담지 않는다. 연결한 날에만 세어져 늘고 준 것처럼 보이기 때문이다.
public struct FolderSizeSample: Equatable {
    public static let minimumSize: Int64 = 1_000_000
    /// 색인 루트에서 몇 단계 아래까지 담는지.
    public static let maximumDepth = 8

    public var date: Date
    /// 무엇을 셌는지(색인 루트와 제외 규칙)의 지문. 다른 기록끼리는 견줄 수 없다.
    public var coverage: String
    /// 그때 읽지 못한 폴더(권한 없음, 동의 대기). 이 폴더들의 크기는 빠져 있다.
    public var unreadable: [String]
    /// 시동 디스크에 남은 공간. 모르면 nil.
    public var availableBytes: Int64?
    /// 폴더의 실제 경로(경로순)와 그 크기. 담긴 폴더의 상위 폴더는 루트까지 모두 담겨 있다.
    public let paths: [String]
    public let sizes: [Int64]

    /// `folders`의 순서는 상관없다.
    public init(
        date: Date, coverage: String, unreadable: [String] = [], availableBytes: Int64? = nil,
        folders: [(path: String, size: Int64)]
    ) {
        self.date = date
        self.coverage = coverage
        self.unreadable = unreadable
        self.availableBytes = availableBytes
        // 이웃한 경로가 앞부분을 나눠 가져야 잘 압축된다.
        let sorted = folders.sorted { $0.path < $1.path }
        paths = sorted.map(\.path)
        sizes = sorted.map(\.size)
    }
}

// MARK: - 저장 형식

extension FolderSizeSample: Codable {
    private static let version = 1

    private enum CodingKeys: String, CodingKey {
        case version, date, coverage, unreadable, availableBytes, paths, sizes
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(Int.self, forKey: .version) == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: values, debugDescription: "모르는 버전")
        }
        date = try values.decode(Date.self, forKey: .date)
        coverage = try values.decode(String.self, forKey: .coverage)
        unreadable = try values.decode([String].self, forKey: .unreadable)
        availableBytes = try values.decodeIfPresent(Int64.self, forKey: .availableBytes)
        paths = try values.decode([String].self, forKey: .paths)
        sizes = try values.decode([Int64].self, forKey: .sizes)
        guard paths.count == sizes.count else {
            throw DecodingError.dataCorruptedError(forKey: .sizes, in: values, debugDescription: "경로와 크기의 수가 다름")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(Self.version, forKey: .version)
        try values.encode(date, forKey: .date)
        try values.encode(coverage, forKey: .coverage)
        try values.encode(unreadable, forKey: .unreadable)
        try values.encodeIfPresent(availableBytes, forKey: .availableBytes)
        try values.encode(paths, forKey: .paths)
        try values.encode(sizes, forKey: .sizes)
    }

    /// 파일에 쓰는 형태(압축한 JSON).
    func compressed() throws -> Data {
        try (JSONEncoder().encode(self) as NSData).compressed(using: .lzfse) as Data
    }

    init(compressed data: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: (data as NSData).decompressed(using: .lzfse) as Data)
    }
}
