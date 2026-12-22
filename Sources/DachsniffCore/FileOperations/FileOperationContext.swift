import Foundation

/// 사용자가 취소했다.
struct FileOperationCancelled: Error {}
/// 충돌에서 "중단"을 골랐다.
struct FileOperationStopped: Error {}

/// 작업 하나가 실행되는 동안의 공유 상태: 취소·일시 정지, 진행률, 충돌 질문.
/// 작업 스레드와 큐(취소 요청, 사용자 응답)가 함께 쓰는 상태를 잠금으로 보호한다.
final class FileOperationContext {
    /// 테스트에서 경로를 강제하기 위한 설정. 앱에서는 기본값을 쓴다.
    struct Tuning {
        /// false면 APFS 복제(clone)를 쓰지 않고 데이터를 실제로 복사한다(진행 중 취소 시험용).
        var allowsCloning = true
        /// true면 같은 볼륨이어도 다른 볼륨처럼 "복사 후 삭제"로 옮긴다.
        var forcesCrossVolumeMoves = false
        /// 데이터 조각을 복사할 때마다 불린다(작업 스레드).
        var onDataChunk: (() -> Void)?
        var trashUnavailable = false
        var availableCapacity: ((URL) -> Int64?)?
        /// 볼륨의 파일 크기 한도 대신 쓴다.
        var maximumFileSize: Int64?
        /// 그 경로의 볼륨이 확장 속성을 `._이름` 파일에 두는지. 디스크 이미지 없이 ExFAT의 규칙을 시험할 때 쓴다.
        var usesAttributeFiles: ((String) -> Bool)?
    }

    let kind: FileOperationKind
    let retry: RetrySelection?
    let tuning: Tuning
    /// 작업 스레드에서 불린다. 받는 쪽이 원하는 큐로 넘긴다.
    var onProgress: ((FileOperationProgress) -> Void)?
    var onStateChange: ((FileOperationSnapshot.State) -> Void)?

    private let condition = NSCondition()
    private var cancelled = false
    private var paused = false
    private var asking = false
    private var progress = FileOperationProgress()
    private var lastPublished = Date.distantPast
    private var memory = ConflictMemory()
    private enum Answer {
        case conflict(ConflictResolution)
        case confirmation(Bool)
    }
    private var pendingAnswer: Answer?
    let confirmation: FileOperationConfirmation?
    private var questionToken = 0
    private let resolver: FileConflictResolver?
    private let defaultAction: ConflictAction
    private let deliver: (@escaping () -> Void) -> Void

    init(
        kind: FileOperationKind,
        resolver: FileConflictResolver?,
        confirmation: FileOperationConfirmation? = nil,
        retry: RetrySelection? = nil,
        defaultAction: ConflictAction,
        tuning: Tuning = Tuning(),
        deliver: @escaping (@escaping () -> Void) -> Void
    ) {
        self.kind = kind
        self.resolver = resolver
        self.confirmation = confirmation
        self.retry = retry
        self.defaultAction = defaultAction
        self.tuning = tuning
        self.deliver = deliver
    }

    func usesAttributeFiles(_ path: String) -> Bool {
        tuning.usesAttributeFiles?(path) ?? FileSystemPrimitives.usesAttributeFiles(path)
    }

    // MARK: - 취소와 일시 정지

    var isCancelled: Bool {
        condition.lock()
        defer { condition.unlock() }
        return cancelled
    }

    func cancel() {
        condition.lock()
        cancelled = true
        condition.broadcast()
        condition.unlock()
        onStateChange?(.cancelling)
    }

    /// 큐의 잠금 아래에서 호출한다. 큐로 콜백하지 않고 현재 진행률을 함께 반환한다.
    func setPaused(_ value: Bool) -> FileOperationProgress? {
        condition.lock()
        defer { condition.unlock() }
        guard !cancelled, !asking, paused != value else { return nil }
        paused = value
        if !value { condition.broadcast() }
        return progress
    }

    /// 항목 사이와 복사 조각 사이에서 부른다. 일시 정지 중이면 기다리고, 취소됐으면 던진다.
    func checkpoint() throws {
        condition.lock()
        defer { condition.unlock() }
        if paused, !cancelled {
            // 마지막 조각이 0.1초 알림 간격 안에 들어가도 실제 멈춘 위치를 보여 준다.
            let snapshot = progress
            condition.unlock()
            onProgress?(snapshot)
            condition.lock()
        }
        while paused, !cancelled {
            condition.wait()
        }
        if cancelled { throw FileOperationCancelled() }
    }

    // MARK: - 충돌

    /// 충돌 하나를 해결한다. 해결자가 있으면 답이 올 때까지 이 스레드를 막는다.
    func resolve(_ conflict: FileConflict) throws -> ConflictAction {
        if let remembered = memory.remembered(for: conflict) { return ConflictMemory.normalized(remembered, for: conflict) }
        guard let resolver else { return ConflictMemory.normalized(defaultAction, for: conflict) }

        let answer = try ask { reply in resolver(conflict) { reply(.conflict($0)) } }
        guard case .conflict(let resolution) = answer else { throw FileOperationStopped() }
        memory.remember(resolution)
        return ConflictMemory.normalized(resolution.action, for: conflict)
    }

    func confirm(_ warning: FileOperationWarning) throws {
        guard let confirmation else { throw FileOperationStopped() }
        let answer = try ask { reply in confirmation(warning) { reply(.confirmation($0)) } }
        guard case .confirmation(true) = answer else { throw FileOperationStopped() }
        try checkpoint()
    }

    private func ask(_ present: @escaping (@escaping (Answer) -> Void) -> Void) throws -> Answer {
        condition.lock()
        while paused && !cancelled { condition.wait() }
        guard !cancelled else { condition.unlock(); throw FileOperationCancelled() }
        asking = true
        questionToken += 1
        let token = questionToken
        pendingAnswer = nil
        condition.unlock()
        onStateChange?(.waitingForConflict)

        deliver { [weak self] in
            guard self?.isCancelled == false else { return }
            present { [weak self] resolution in
                guard let self else { return }
                self.condition.lock()
                if self.questionToken == token, self.pendingAnswer == nil {
                    self.pendingAnswer = resolution
                    self.condition.broadcast()
                }
                self.condition.unlock()
            }
        }

        condition.lock()
        while pendingAnswer == nil, !cancelled {
            condition.wait()
        }
        let answer = pendingAnswer
        pendingAnswer = nil
        questionToken += 1
        let wasCancelled = cancelled
        asking = false
        condition.unlock()

        guard let answer, !wasCancelled else { throw FileOperationCancelled() }
        onStateChange?(.running)
        return answer
    }

    // MARK: - 진행률

    func setCurrentItem(_ url: URL?) {
        update { $0.currentItem = url }
    }

    func addCompleted(items: Int = 0, bytes: Int64 = 0) {
        update {
            $0.completedItems += items
            $0.completedBytes += bytes
        }
    }

    /// 여유 공간을 검사하기 전 항목 수와 바이트 합계를 알린다.
    func setTotals(items: Int, bytes: Int64) {
        update(force: true) {
            $0.totalItems = items
            $0.totalBytes = bytes
        }
    }

    var currentProgress: FileOperationProgress {
        condition.lock()
        defer { condition.unlock() }
        return progress
    }

    /// 마지막 상태를 무조건 알린다.
    func flushProgress() {
        update(force: true) { _ in }
    }

    /// 알림은 0.1초에 한 번으로 줄인다. 큰 폴더 복사에서 메인 스레드가 넘치지 않게 하기 위해서다.
    private func update(force: Bool = false, _ change: (inout FileOperationProgress) -> Void) {
        condition.lock()
        change(&progress)
        let now = Date()
        let shouldPublish = force || now.timeIntervalSince(lastPublished) >= 0.1
        if shouldPublish { lastPublished = now }
        let snapshot = progress
        condition.unlock()
        if shouldPublish { onProgress?(snapshot) }
    }
}
