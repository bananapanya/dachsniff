import Darwin
import Foundation

/// copyfile(3)로 항목 하나(폴더면 통째로)를 복사한다.
/// - 같은 APFS 볼륨이면 복제(clone)되어 즉시 끝난다.
/// - 메타데이터, 확장 속성, 리소스 포크, ACL을 보존하고 심볼릭 링크는 링크로 복사한다.
/// - 대상은 항상 임시 이름이다. 실패·취소하면 만든 것을 지우고 던진다. 최종 이름으로 바꾸는 것은 호출자 몫이다.
struct FileCopier {
    let context: FileOperationContext

    func copy(_ source: URL, to temporary: URL) throws {
        let tracker = CopyTracker(context: context)
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(copyCallback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(tracker).toOpaque())

        var flags = COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW | COPYFILE_EXCL
        if context.tuning.allowsCloning { flags |= COPYFILE_CLONE }

        let status = withExtendedLifetime(tracker) {
            copyfile(source.path, temporary.path, state, copyfile_flags_t(flags))
        }
        let savedErrno = errno
        guard status != 0 else { return }

        try? FileManager().removeItem(at: temporary)
        if tracker.wasCancelled || context.isCancelled { throw FileOperationCancelled() }
        let code = tracker.failureErrno != 0 ? tracker.failureErrno : savedErrno
        let failedURL = tracker.failedPath.map { URL(fileURLWithPath: $0) } ?? source
        throw FileOperationError.classify(FileSystemPrimitives.posixError(code, url: failedURL), url: source)
    }
}

/// copyfile 콜백이 쓰는 상태. 콜백은 복사하는 스레드에서만 불린다.
private final class CopyTracker {
    let context: FileOperationContext
    var copiedInCurrentFile: Int64 = 0
    var wasCancelled = false
    var failureErrno: Int32 = 0
    var failedPath: String?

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
            context.addCompleted(items: 1, bytes: max(0, size - copiedInCurrentFile))
            copiedInCurrentFile = 0
        case (COPYFILE_RECURSE_DIR, COPYFILE_START):
            guard proceed() else { return COPYFILE_QUIT }
            context.setCurrentItem(source.map { URL(fileURLWithPath: $0) })
            context.addCompleted(items: 1)
        case (COPYFILE_COPY_DATA, COPYFILE_PROGRESS):
            var copied: off_t = 0
            copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
            let delta = Int64(copied) - copiedInCurrentFile
            if delta > 0 {
                copiedInCurrentFile = Int64(copied)
                context.addCompleted(bytes: delta)
            }
            context.tuning.onDataChunk?()
            guard proceed() else { return COPYFILE_QUIT }
        default:
            break
        }
        return COPYFILE_CONTINUE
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
