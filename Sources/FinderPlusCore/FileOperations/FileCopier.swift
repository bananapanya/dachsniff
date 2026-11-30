import Darwin
import Foundation

/// copyfile(3)로 항목 하나(폴더면 통째로)를 복사한다.
/// - 같은 APFS 볼륨이면 복제(clone)되어 즉시 끝난다.
/// - 메타데이터, 확장 속성, 리소스 포크, ACL을 보존하고 심볼릭 링크는 링크로 복사한다.
/// - 대상은 항상 임시 이름이다. 실패·취소하면 만든 것을 지우고 던진다. 최종 이름으로 바꾸는 것은 호출자 몫이다.
struct FileCopier {
    let context: FileOperationContext

    func copy(_ source: URL, to temporary: URL) throws {
        let cloning = context.tuning.allowsCloning
        guard let failure = attempt(source, to: temporary, cloning: cloning) else { return }
        // COPYFILE_CLONE로 폴더를 복사하면 하위 폴더의 권한·잠금을 먼저 입힌 뒤 그 안을 채우려다 실패한다
        // (쓰기 금지 폴더면 EACCES, 잠긴 폴더면 EPERM. 그런 폴더가 든 폴더는 하나도 복사되지 않는다).
        // 복제 없이 다시 하면 권한과 잠금을 끝에 입혀 성공한다.
        if cloning, failure.code == EACCES || failure.code == EPERM, !failure.cancelled,
           FileSystemPrimitives.isDirectory(source) {
            context.addCompleted(items: -failure.reportedItems, bytes: -failure.reportedBytes)
            guard let retry = attempt(source, to: temporary, cloning: false) else { return }
            throw error(for: retry, source: source)
        }
        throw error(for: failure, source: source)
    }

    private struct Failure {
        var code: Int32
        var path: String?
        var cancelled: Bool
        var reportedItems: Int
        var reportedBytes: Int64
    }

    /// 한 번 복사한다. 실패하면 만든 임시 항목을 지우고 실패 정보를 돌려준다.
    private func attempt(_ source: URL, to temporary: URL, cloning: Bool) -> Failure? {
        let tracker = CopyTracker(context: context)
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(copyCallback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(tracker).toOpaque())

        var flags = COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW | COPYFILE_EXCL
        if cloning { flags |= COPYFILE_CLONE }

        let status = withExtendedLifetime(tracker) {
            copyfile(source.path, temporary.path, state, copyfile_flags_t(flags))
        }
        let savedErrno = errno
        guard status != 0 else { return nil }

        // 사본 안에 잠긴 항목이나 쓰기 금지 폴더가 있어도 숨김 임시 항목을 남기지 않는다.
        FileSystemPrimitives.removeTemporaryTree(temporary)
        return Failure(
            code: tracker.failureErrno != 0 ? tracker.failureErrno : savedErrno,
            path: tracker.failedPath,
            cancelled: tracker.wasCancelled || context.isCancelled,
            reportedItems: tracker.reportedItems,
            reportedBytes: tracker.reportedBytes
        )
    }

    private func error(for failure: Failure, source: URL) -> Error {
        if failure.cancelled { return FileOperationCancelled() }
        let failedURL = failure.path.map { URL(fileURLWithPath: $0) } ?? source
        return FileOperationError.classify(FileSystemPrimitives.posixError(failure.code, url: failedURL), url: source)
    }
}

/// copyfile 콜백이 쓰는 상태. 콜백은 복사하는 스레드에서만 불린다.
private final class CopyTracker {
    let context: FileOperationContext
    var copiedInCurrentFile: Int64 = 0
    var wasCancelled = false
    var failureErrno: Int32 = 0
    var failedPath: String?
    /// 이번 시도에서 진행률에 더한 양. 다시 시도할 때 빼기 위해 센다.
    var reportedItems = 0
    var reportedBytes: Int64 = 0

    init(context: FileOperationContext) {
        self.context = context
    }

    func handle(what: Int32, stage: Int32, state: copyfile_state_t?, source: String?) -> Int32 {
        if stage == COPYFILE_ERR {
            failureErrno = errno
            failedPath = source
            return COPYFILE_QUIT
        }
        switch (what, stage) {
        case (COPYFILE_RECURSE_FILE, COPYFILE_START):
            guard proceed() else { return COPYFILE_QUIT }
            copiedInCurrentFile = 0
            context.setCurrentItem(source.map { URL(fileURLWithPath: $0) })
        case (COPYFILE_RECURSE_FILE, COPYFILE_FINISH):
            // 복제되면 데이터 콜백이 오지 않으므로 끝날 때 남은 크기를 더한다.
            let size = source.map { FileSystemPrimitives.fileSize(URL(fileURLWithPath: $0)) } ?? 0
            report(items: 1, bytes: max(0, size - copiedInCurrentFile))
            copiedInCurrentFile = 0
        case (COPYFILE_RECURSE_DIR, COPYFILE_START):
            guard proceed() else { return COPYFILE_QUIT }
            context.setCurrentItem(source.map { URL(fileURLWithPath: $0) })
            report(items: 1)
        case (COPYFILE_COPY_DATA, COPYFILE_PROGRESS):
            var copied: off_t = 0
            copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
            let delta = Int64(copied) - copiedInCurrentFile
            if delta > 0 {
                copiedInCurrentFile = Int64(copied)
                report(bytes: delta)
            }
            context.tuning.onDataChunk?()
            guard proceed() else { return COPYFILE_QUIT }
        default:
            break
        }
        return COPYFILE_CONTINUE
    }

    private func report(items: Int = 0, bytes: Int64 = 0) {
        reportedItems += items
        reportedBytes += bytes
        context.addCompleted(items: items, bytes: bytes)
    }

    /// 일시 정지면 여기서 기다린다. 취소면 false.
    private func proceed() -> Bool {
        do {
            try context.checkpoint()
            return true
        } catch {
            wasCancelled = true
            return false
        }
    }
}

private let copyCallback: copyfile_callback_t = { what, stage, state, source, _, info in
    guard let info else { return COPYFILE_CONTINUE }
    let tracker = Unmanaged<CopyTracker>.fromOpaque(info).takeUnretainedValue()
    return tracker.handle(what: what, stage: stage, state: state, source: source.map { String(cString: $0) })
}
