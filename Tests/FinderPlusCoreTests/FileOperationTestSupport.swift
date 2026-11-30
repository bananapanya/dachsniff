import Foundation
@testable import FinderPlusCore

/// 파일 작업 시험용 임시 디렉터리와 큐.
/// 시험이 휴지통으로 보낸 항목은 이 디렉터리 안에서 만든 것뿐이고, 끝나면 휴지통에서 지운다.
/// 휴지통(~/.Trash)은 동시에 도는 다른 시험 프로세스·작업 트리와 함께 쓴다. 되돌려 놓은 뒤 같은 휴지통 이름을
/// 남의 항목이 차지할 수 있으므로, 지울 때는 경로가 아니라 기록해 둔 정체(볼륨·inode)가 같은 것만 지운다.
final class FileOperationSandbox {
    let root: URL
    let callbackQueue = DispatchQueue(label: "finderplus.tests.file-operations")
    let queue: FileOperationQueue
    private let lock = NSLock()
    private var trashed: [(url: URL, identity: FileItemIdentity)] = []

    init(policy: FileOperationQueue.ConcurrencyPolicy = .perVolume) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-ops-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        queue = FileOperationQueue(callbackQueue: callbackQueue, policy: policy)
    }

    deinit {
        for item in trashed where FileItemIdentity(item.url) == item.identity {
            FileSystemPrimitives.removeTemporaryTree(item.url)
        }
        FileSystemPrimitives.removeTemporaryTree(root)
    }

    // MARK: - 파일 만들기

    func url(_ path: String) -> URL {
        root.appendingPathComponent(path)
    }

    @discardableResult
    func file(_ path: String, _ contents: String = "내용") throws -> URL {
        let url = url(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    @discardableResult
    func folder(_ path: String) throws -> URL {
        let url = url(path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 쓰기 금지 폴더. 끝나면 정리하면서 권한을 되돌린다.
    func readOnlyFolder(_ path: String) throws -> URL {
        let url = try folder(path)
        try makeReadOnly(path)
        return url
    }

    /// 이미 있는 폴더를 쓰기 금지로 만든다.
    func makeReadOnly(_ path: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url(path).path)
    }

    /// 잠금(uchg). 끝나면 정리하면서 푼다.
    func lock(_ path: String) throws {
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: url(path).path)
    }

    /// 시험이 직접 휴지통에 둔 항목도 끝날 때 지운다(지금 그 자리에 있는 것이 이 항목일 때만).
    func adoptTrashed(_ url: URL) {
        guard let identity = FileItemIdentity(url) else { return }
        lock.lock()
        trashed.append((url, identity))
        lock.unlock()
    }

    /// 이름 뒤에 고유 꼬리를 붙인다. 휴지통에서 다른 프로세스의 같은 이름과 겹치지 않게 할 때 쓴다.
    func uniqueName(_ base: String, ext: String = "txt") -> String {
        "\(base)-\(UUID().uuidString.prefix(8)).\(ext)"
    }

    func exists(_ path: String) -> Bool {
        FileSystemPrimitives.exists(url(path))
    }

    func read(_ path: String) -> String? {
        (try? Data(contentsOf: url(path))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// 엔진의 숨김 임시 항목(".이름.finderplus-…") 중 남은 것.
    func leftovers(in path: String = "") -> [String] {
        names(in: path).filter { $0.contains(".finderplus-") }
    }

    /// 폴더의 항목 이름(정렬). 숨김 항목도 포함한다.
    func names(in path: String = "") -> [String] {
        let folder = path.isEmpty ? root : url(path)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    // MARK: - 실행

    func run(_ operation: FileOperation, options: FileOperationOptions = FileOperationOptions()) async -> FileOperationResult {
        let result = await withCheckedContinuation { continuation in
            queue.add(operation, options: options) { continuation.resume(returning: $0) }
        }
        track(result)
        return result
    }

    func undo() async -> FileOperationResult? {
        await revert(isUndo: true)
    }

    func redo() async -> FileOperationResult? {
        await revert(isUndo: false)
    }

    /// 실행 취소 목록은 `callbackQueue`에서 갱신되므로 그 뒤에 읽는다.
    func undoState() -> (undo: String?, redo: String?) {
        callbackQueue.sync { (queue.undoStack.undoActionName, queue.undoStack.redoActionName) }
    }

    /// 작업이 휴지통으로 보낸 항목을 기억한다. 작업이 끝난 직후라 그 자리의 항목은 이 작업이 보낸 것이다.
    func track(_ result: FileOperationResult) {
        for effect in result.record.effects {
            if case .trashed(_, let trashURL) = effect { adoptTrashed(trashURL) }
        }
    }

    private func revert(isUndo: Bool) async -> FileOperationResult? {
        let result: FileOperationResult? = await withCheckedContinuation { continuation in
            let id = isUndo
                ? queue.undo { continuation.resume(returning: $0) }
                : queue.redo { continuation.resume(returning: $0) }
            if id == nil { continuation.resume(returning: nil) }
        }
        if let result { track(result) }
        return result
    }
}

/// 충돌 해결자 시험용: 정해진 답을 차례로 주고, 받은 충돌을 기록한다.
final class ScriptedResolver {
    private let lock = NSLock()
    private var answers: [ConflictResolution]
    private(set) var conflicts: [FileConflict] = []

    init(_ answers: [ConflictResolution]) {
        self.answers = answers
    }

    var askedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return conflicts.count
    }

    var resolver: FileConflictResolver {
        { [self] conflict, reply in
            lock.lock()
            conflicts.append(conflict)
            let answer = answers.isEmpty ? ConflictResolution(.skip) : answers.removeFirst()
            lock.unlock()
            reply(answer)
        }
    }
}

/// 문이 열릴 때까지 해결자가 답하지 않게 해 작업을 붙잡아 둔다.
final class ConflictGate {
    private let lock = NSLock()
    private var pendingReply: ((ConflictResolution) -> Void)?
    private var asked = false
    let answer: ConflictResolution

    init(answer: ConflictResolution = ConflictResolution(.skip)) {
        self.answer = answer
    }

    var resolver: FileConflictResolver {
        { [self] _, reply in
            lock.lock()
            pendingReply = reply
            asked = true
            lock.unlock()
        }
    }

    var wasAsked: Bool {
        lock.lock()
        defer { lock.unlock() }
        return asked
    }

    func open() {
        lock.lock()
        let reply = pendingReply
        pendingReply = nil
        lock.unlock()
        reply?(answer)
    }
}

/// 조건이 참이 될 때까지 기다린다(최대 `timeout`초).
func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return condition()
}

extension FileOperationOptions {
    /// 같은 볼륨이어도 다른 볼륨처럼 "복사 후 삭제"로 옮긴다.
    static var crossVolume: FileOperationOptions {
        var options = FileOperationOptions()
        options.tuning.forcesCrossVolumeMoves = true
        return options
    }
}
