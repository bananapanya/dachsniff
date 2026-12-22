import Foundation

/// 심볼릭 링크가 폴더를 가리키는지 알아본다. 목록 하나를 읽는 동안 쓴다.
///
/// 서버와 끊긴 네트워크 볼륨은 답하는 데 몇 분이 걸린다. 그런 곳을 가리키는 링크 하나 때문에 목록 전체가 멈추지 않게
/// 잠깐만 기다리고, 답이 없으면 폴더가 아닌 것으로 본다.
struct LinkTargetReader {
    /// 답하지 않는 링크를 다시 물어도 읽기를 더 쌓지 않는다.
    private static let shared = BackgroundValueCache<String, Bool>(countLimit: 64, resolve: isFolder)

    private let answers: BackgroundValueCache<String, Bool>
    private let waitLimit: TimeInterval
    private lazy var mounts = MountTable.current()
    /// 한 번 답을 못 받았으면 나머지 링크는 기다리지 않는다.
    private var gaveUp = false

    init(answers: BackgroundValueCache<String, Bool> = shared, waitLimit: TimeInterval = 1, mounts: MountTable? = nil) {
        self.answers = answers
        self.waitLimit = waitLimit
        if let mounts { self.mounts = mounts }
    }

    mutating func leadsToFolder(_ link: URL) -> Bool {
        guard let target = Self.destination(of: link) else { return false }
        if mounts.canCheck(target) { return Self.isFolder(link.path) }
        answers.refresh(link.path)
        guard answers.wait(for: [link.path], timeout: gaveUp ? 0 : waitLimit) else {
            gaveUp = true
            return false
        }
        return answers.value(for: link.path) ?? false
    }

    /// 링크에 적힌 주소. 링크가 아니면 nil. 폴더인지 알려 주지 않으면 URL이 대상을 디스크에서 확인한다.
    static func destination(of link: URL) -> URL? {
        guard let path = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: false, relativeTo: link.deletingLastPathComponent()).standardized
    }

    private static func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
