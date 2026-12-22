import Darwin
import Foundation

/// copyfile(3)로 항목 하나(폴더면 통째로)를 복사한다.
/// - 같은 APFS 볼륨이면 복제(clone)되어 즉시 끝난다.
/// - 메타데이터, 확장 속성, 리소스 포크, ACL을 보존하고 심볼릭 링크는 링크로 복사한다.
/// - 대상은 항상 임시 이름이다. 실패·취소하면 만든 것을 지우고 던진다. 최종 이름으로 바꾸는 것은 호출자 몫이다.
struct FileCopier {
    let context: FileOperationContext

    /// - Returns: 대상 볼륨이 담지 못해 뺀 파일. 원본에만 남아 있으므로 원본을 지우면 안 된다.
    func copy(_ source: URL, to temporary: URL) throws -> [URL] {
        let cloning = context.tuning.allowsCloning
        var result = attempt(source, to: temporary, cloning: cloning)
        // COPYFILE_CLONE로 폴더를 복사하면 하위 폴더의 권한·잠금을 먼저 입힌 뒤 그 안을 채우려다 실패한다
        // (쓰기 금지 폴더면 EACCES, 잠긴 폴더면 EPERM. 그런 폴더가 든 폴더는 하나도 복사되지 않는다).
        // 복제 없이 다시 하면 권한과 잠금을 끝에 입혀 성공한다.
        if case .failure(let failure) = result, cloning, failure.code == EACCES || failure.code == EPERM,
           !failure.cancelled, FileSystemPrimitives.isDirectory(source) {
            context.addCompleted(items: -failure.reportedItems, bytes: -failure.reportedBytes)
            result = attempt(source, to: temporary, cloning: false)
        }
        switch result {
        case .success(let leftOut): return leftOut
        case .failure(let failure): throw error(for: failure, source: source)
        }
    }

    private struct Failure: Error {
        var code: Int32
        var path: String?
        var cancelled: Bool
        var reportedItems: Int
        var reportedBytes: Int64
    }

    /// 한 번 복사하고 뺀 파일을 돌려준다. 실패하면 만든 임시 항목을 지운다.
    private func attempt(_ source: URL, to temporary: URL, cloning: Bool) -> Result<[URL], Failure> {
        let tracker = CopyTracker(context: context, root: source.path, target: temporary.deletingLastPathComponent().path)
        let status = tracker.copy(source.path, to: temporary.path, COPYFILE_ALL | (cloning ? COPYFILE_CLONE : 0))
        let savedErrno = errno
        guard status != 0 else { return .success(tracker.leftOut) }

        // 사본 안에 잠긴 항목이나 쓰기 금지 폴더가 있어도 숨김 임시 항목을 남기지 않는다.
        FileSystemPrimitives.removeTemporaryTree(temporary)
        return .failure(Failure(
            code: tracker.failureErrno != 0 ? tracker.failureErrno : savedErrno,
            path: tracker.failedPath,
            cancelled: tracker.wasCancelled || context.isCancelled,
            reportedItems: tracker.reportedItems,
            reportedBytes: tracker.reportedBytes
        ))
    }

    private func error(for failure: Failure, source: URL) -> Error {
        if failure.cancelled { return FileOperationCancelled() }
        // 폴더를 복사하다 멈추면 폴더가 아니라 걸린 항목을 알린다.
        let failedURL = failure.path.map { URL(fileURLWithPath: $0) } ?? source
        return FileOperationError.classify(FileSystemPrimitives.posixError(failure.code, url: failedURL), url: failedURL)
    }
}

/// copyfile 콜백이 쓰는 상태. 콜백은 복사하는 스레드에서만 불린다.
private final class CopyTracker {
    let context: FileOperationContext
    private let root: String
    private let target: String
    private lazy var sourceUsesAttributeFiles = context.usesAttributeFiles(root)
    private lazy var targetUsesAttributeFiles = context.usesAttributeFiles(target)
    /// 대상 볼륨이 담지 못해 뺀 파일.
    private(set) var leftOut: [URL] = []
    var copiedInCurrentFile: Int64 = 0
    /// 지금 파일이 진행률의 합계에 들어 있는지. FileManager로 세는 준비 단계는 폴더 안의 `._` 파일을 보지 못한다.
    private var isCounted = true
    /// 속성을 빼고 한 파일을 다시 복사하는 중인지.
    private var isRetrying = false
    var wasCancelled = false
    var failureErrno: Int32 = 0
    var failedPath: String?
    /// 이번 시도에서 진행률에 더한 양. 다시 시도할 때 빼기 위해 센다.
    var reportedItems = 0
    var reportedBytes: Int64 = 0

    /// - Parameter target: 사본이 들어갈 폴더.
    init(context: FileOperationContext, root: String, target: String) {
        self.context = context
        self.root = root
        self.target = target
    }

    /// copyfile(3)를 부른다. 실패하면 0이 아닌 값을 돌려주고 `errno`에 까닭을 남긴다.
    func copy(_ source: String, to destination: String, _ flags: Int32) -> Int32 {
        let state = copyfile_state_alloc()
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(copyCallback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(self).toOpaque())
        let status = withExtendedLifetime(self) {
            copyfile(source, destination, state, copyfile_flags_t(flags | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW | COPYFILE_EXCL))
        }
        let savedErrno = errno
        copyfile_state_free(state)
        errno = savedErrno
        return status
    }

    func handle(what: Int32, stage: Int32, state: copyfile_state_t?, source: String?, destination: String?) -> Int32 {
        if stage == COPYFILE_ERR {
            let code = errno
            if code == ENOATTR, let source, let destination, copiesWithoutAttributes(what, source, destination) {
                return COPYFILE_CONTINUE
            }
            // 속성 없이 다시 하다가 실패했으면 그 까닭이 이미 들어 있다.
            if failureErrno == 0 { failureErrno = code }
            failedPath = source
            return COPYFILE_QUIT
        }
        switch (what, stage) {
        case (COPYFILE_RECURSE_FILE, COPYFILE_START):
            guard proceed() else { return COPYFILE_QUIT }
            copiedInCurrentFile = 0
            isCounted = true
            let url = source.map { URL(fileURLWithPath: $0) }
            context.setCurrentItem(url)
            if let source, let destination, let url, source != root {
                let hasName = AttributeFile.hasName(url)
                isCounted = !hasName || !FileSystemPrimitives.isRegularFile(url)
                if skipsSpecialFile(source, destination) || hasName && skipsAttributeFile(url) {
                    report(items: 1)
                    return COPYFILE_SKIP
                }
            }
        case (COPYFILE_RECURSE_FILE, COPYFILE_FINISH):
            // 복제되면 데이터 콜백이 오지 않으므로 끝날 때 남은 크기를 더한다.
            let size = source.map { FileSystemPrimitives.fileSize(URL(fileURLWithPath: $0)) } ?? 0
            report(items: 1, bytes: max(0, size - copiedInCurrentFile))
            copiedInCurrentFile = 0
            keepCreationDate(source, destination)
        case (COPYFILE_RECURSE_DIR_CLEANUP, COPYFILE_FINISH):
            keepCreationDate(source, destination)
        case (COPYFILE_RECURSE_DIR, COPYFILE_START):
            guard proceed() else { return COPYFILE_QUIT }
            isCounted = true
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

    private func keepCreationDate(_ source: String?, _ destination: String?) {
        guard let source, let destination else { return }
        FileSystemPrimitives.copyCreationDate(from: source, to: destination)
    }

    /// 확장 속성을 `._` 파일에 두는 볼륨에서 그 파일이 손상되었거나(디스크를 추출하지 않고 뽑은 경우 등) 보통 파일이면
    /// macOS는 본 항목의 속성을 읽지 못하고, copyfile은 그 항목에서 폴더 전체를 실패시킨다. 속성만 빼고 다시 복사한다.
    private func copiesWithoutAttributes(_ what: Int32, _ source: String, _ destination: String) -> Bool {
        guard sourceUsesAttributeFiles, !isRetrying else { return false }
        switch what {
        case COPYFILE_RECURSE_FILE:
            // 실패한 시도가 만든 파일을 치운다. 진행률은 다시 복사하면서 더해진다.
            unlink(destination)
            isRetrying = true
            defer { isRetrying = false }
            return copy(source, to: destination, COPYFILE_DATA | COPYFILE_STAT | COPYFILE_ACL) == 0
        case COPYFILE_RECURSE_DIR:
            // 폴더는 이미 만들어졌다. 날짜와 권한은 안을 다 채운 뒤에 입힌다.
            return FileSystemPrimitives.isDirectory(URL(fileURLWithPath: destination))
        default:
            return false
        }
    }

    /// 폴더 안의 소켓과 파이프에는 옮길 내용이 없고 copyfile은 여기서 폴더 전체를 실패시킨다.
    /// `cp -R`처럼 소켓은 건너뛰고(git, gpg 등이 폴더 안에 소켓을 둔다) 파이프는 볼륨이 지원하면 새로 만든다.
    private func skipsSpecialFile(_ source: String, _ destination: String) -> Bool {
        var info = stat()
        guard lstat(source, &info) == 0 else { return false }
        let type = info.st_mode & S_IFMT
        if type == S_IFIFO { _ = mkfifo(destination, info.st_mode & 0o7777) }
        return type == S_IFSOCK || type == S_IFIFO
    }

    /// 확장 속성을 저장하지 못하는 볼륨을 오갈 때 본 항목 옆의 `._이름` 파일을 건너뛸지.
    /// - 본 항목의 속성만 들어 있으면 건너뛴다. 속성은 본 항목과 함께 옮겨진다. 복사하면 내장 디스크에 찌꺼기로 남고,
    ///   대상이 그런 볼륨이면 본 항목이 만든 같은 이름의 파일과 부딪혀 폴더 전체가 실패한다.
    /// - 다른 내용이 들어 있는데 대상이 그런 볼륨이면 둘 다 담을 수 없다. 빼고 `leftOut`으로 알린다.
    private func skipsAttributeFile(_ url: URL) -> Bool {
        switch AttributeFile.handling(of: url, from: sourceUsesAttributeFiles, to: targetUsesAttributeFiles) {
        case .ordinary: return false
        case .carried: return true
        case .leftOut:
            leftOut.append(url)
            return true
        }
    }

    private func report(items: Int = 0, bytes: Int64 = 0) {
        guard isCounted else { return }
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

private let copyCallback: copyfile_callback_t = { what, stage, state, source, destination, info in
    guard let info else { return COPYFILE_CONTINUE }
    let tracker = Unmanaged<CopyTracker>.fromOpaque(info).takeUnretainedValue()
    return tracker.handle(
        what: what, stage: stage, state: state,
        source: source.map { String(cString: $0) }, destination: destination.map { String(cString: $0) })
}
