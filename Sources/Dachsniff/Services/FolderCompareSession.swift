import DachsniffCore
import Foundation

/// 폴더 비교 하나. 비교(`FolderComparer`)를 백그라운드에서 돌리고, 날짜만 다른 항목이 있으면 이어서 내용을 확인한다
/// (`FolderContentChecker`). 메인 스레드에서만 쓰고 콜백도 메인 스레드로 온다.
final class FolderCompareSession {
    enum State: Equatable {
        /// 아직 시작하지 않았다.
        case waiting
        case comparing(FolderComparer.Progress)
        /// 결과가 나오기 전에 멈췄다.
        case stopped
        case failed(FolderComparer.Failure)
        case compared
    }

    private(set) var state = State.waiting
    private(set) var comparison: FolderComparison?
    /// 날짜만 다른 항목의 내용을 확인하는 중이면 그 진행률.
    private(set) var checking: FolderContentChecker.Progress?
    /// 내용을 읽는 동안 연결이 끊긴 쪽. 그때까지 찾은 결과는 남아 있다.
    private(set) var disconnectedSide: FolderCompareSide?
    /// 비교를 시작할 때마다 늘어난다. 줄 번호는 같은 비교 안에서만 통한다.
    private(set) var generation = 0
    /// 비교하는 두 폴더의 `FolderKey`. 비교를 시작하고 조금 뒤에 정해진다. 다른 작업이 그 안을 바꿨는지 보는 데 쓴다.
    private(set) var folderKeys: BothSides<String>?

    /// 상태나 결과가 바뀌었을 때. 인자는 줄이 바뀌었는지.
    var onChange: ((_ rowsChanged: Bool) -> Void)?
    /// 비교를 시작한 뒤 다른 앱이 폴더 안을 바꿨을 때. 경로는 그쪽 폴더에서의 상대 경로다.
    var onOutsideChange: ((FolderCompareSide, [String]) -> Void)?

    /// 파일을 모두 읽는 비교가 끝까지 갔을 때(연결이 끊긴 것도 포함). 중단하면 불리지 않는다.
    var onContentsChecked: (() -> Void)?

    private var cancellation = SearchCancellation()
    private var estimator = RemainingTimeEstimator()
    /// 확인했지만 아직 `comparison`에 넣지 않은 결과.
    private var matches: [Int: FolderContentMatch] = [:]
    private var nextApply: TimeInterval = 0
    private var watcher: FolderCompareWatcher?
    /// 파일을 모두 읽는 동안 Mac이 잠들지 않게 한다.
    private var readingActivity: NSObjectProtocol?

    var isRunning: Bool {
        if case .comparing = state { return true }
        return checking != nil
    }

    /// 내용을 다 읽을 때까지 남은 시간. 아직 모르면 nil.
    /// 작은 파일부터 읽어 처음에는 느리므로, 그 속도로 큰 파일의 시간을 잘못 어림하지 않게 조금 읽은 뒤부터 준다.
    var remainingSeconds: TimeInterval? {
        guard let checking, checking.checkedBytes >= checking.totalBytes / 20 else { return nil }
        return estimator.remaining(for: Self.transferProgress(checking))
    }

    private static func transferProgress(_ checking: FolderContentChecker.Progress) -> FileOperationProgress {
        var progress = FileOperationProgress()
        progress.completedBytes = checking.checkedBytes
        progress.totalBytes = checking.totalBytes
        return progress
    }

    deinit {
        cancellation.cancel()
        endReadingActivity()
    }

    // MARK: - 시작과 중단

    /// - Parameter checksContents: 크기와 수정일이 같은 파일도 내용을 비교할지.
    func start(left: URL, right: URL, checksContents: Bool = false) {
        let token = replaceToken()
        generation += 1
        watcher = nil
        let generation = self.generation
        comparison = nil
        disconnectedSide = nil
        folderKeys = nil
        state = .comparing(.init())
        onChange?(true)
        // 응답 없는 볼륨에서는 오래 멈출 수 있어 공용 스레드를 쓰지 않는다.
        run("Dachsniff.FolderCompare") { [weak self] in
            let keys = BothSides(left: left, right: right).map(FolderKey.of)
            // 읽기 전에 지켜보기 시작해야 이미 읽은 폴더가 바뀐 것을 놓치지 않는다.
            let watcher = FolderCompareWatcher(left: left, right: right, queue: .main) { side, paths in
                guard let self, self.generation == generation else { return }
                self.onOutsideChange?(side, paths)
            }
            self?.publish(token) {
                $0.folderKeys = keys
                $0.watcher = watcher
            }
            let result = Result {
                try FolderComparer(left: left, right: right, checksContents: checksContents, cancellation: token).run { progress in
                    self?.publish(token) { $0.show(.comparing(progress)) }
                }
            }
            self?.publish(token) { $0.finish(result, token) }
        }
    }

    /// 멈춘다. 이미 나온 결과는 남긴다.
    func stop() {
        guard isRunning else { return }
        _ = replaceToken()
        if case .comparing = state {
            state = .stopped
            watcher = nil
        }
        applyMatches()
        comparison?.releaseUnchecked()
        onChange?(false)
    }

    /// 결과가 맞지 않는다는 것을 이미 알면 더 지켜볼 것이 없다.
    func stopWatching() { watcher = nil }

    /// 복사해서 같아진 줄을 뺀다.
    func removeRows(_ ids: Set<Int>) {
        guard !ids.isEmpty else { return }
        comparison?.removeRows(ids)
        onChange?(true)
    }

    // MARK: - 내부

    /// 돌고 있던 일을 멈추고, 그것이 늦게 보내는 결과를 버린다.
    private func replaceToken() -> SearchCancellation {
        cancellation.cancel()
        cancellation = SearchCancellation()
        checking = nil
        endReadingActivity()
        return cancellation
    }

    private func endReadingActivity() {
        if let readingActivity { ProcessInfo.processInfo.endActivity(readingActivity) }
        readingActivity = nil
    }

    private func run(_ name: String, _ body: @escaping () -> Void) {
        let thread = Thread(block: body)
        thread.name = name
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// 아무 스레드에서나 부른다.
    private func publish(_ token: SearchCancellation, _ change: @escaping (FolderCompareSession) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.cancellation === token else { return }
            change(self)
        }
    }

    private func show(_ state: State) {
        self.state = state
        onChange?(false)
    }

    private func finish(_ result: Result<FolderComparison?, Error>, _ token: SearchCancellation) {
        switch result {
        case .success(let comparison?):
            self.comparison = comparison
            state = .compared
            if comparison.needsContentCheck { checkContents(of: comparison, token) }
            onChange?(true)
        case .success(nil):
            show(.stopped)
        case .failure(let error):
            show(.failed(error as? FolderComparer.Failure ?? .unreadable(.left)))
        }
    }

    private func checkContents(of comparison: FolderComparison, _ token: SearchCancellation) {
        checking = .init()
        estimator = RemainingTimeEstimator()
        matches = [:]
        nextApply = 0
        if comparison.contentCheck != nil {
            readingActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "두 폴더의 파일 내용 비교")
        }
        run("Dachsniff.FolderContents") { [weak self] in
            let checker = FolderContentChecker(comparison, cancellation: token) { matches, progress in
                self?.publish(token) { $0.receive(matches, progress) }
            }
            checker.run()
            let disconnected = checker.disconnectedSide()
            self?.publish(token) { $0.finishChecking(disconnected) }
        }
    }

    private func receive(_ new: [Int: FolderContentMatch], _ progress: FolderContentChecker.Progress) {
        matches.merge(new) { $1 }
        checking = progress
        estimator.record(Self.transferProgress(progress), state: .running, at: Date())
        if ProcessInfo.processInfo.systemUptime >= nextApply { applyMatches() }
        onChange?(false)
    }

    private func finishChecking(_ disconnected: FolderCompareSide?) {
        checking = nil
        disconnectedSide = disconnected
        endReadingActivity()
        applyMatches()
        comparison?.releaseUnchecked()
        onChange?(false)
        if comparison?.contentCheck != nil { onContentsChecked?() }
    }

    private func applyMatches() {
        guard !matches.isEmpty else { return }
        let start = ProcessInfo.processInfo.systemUptime
        let rowsChanged = comparison?.apply(matches) ?? false
        matches = [:]
        onChange?(rowsChanged)
        // 줄이 아주 많으면 다시 그리는 데도 시간이 걸린다. 그 때문에 창이 버벅이지 않게 사이를 띄운다.
        let end = ProcessInfo.processInfo.systemUptime
        nextApply = end + max(0.5, (end - start) * 10)
    }
}
