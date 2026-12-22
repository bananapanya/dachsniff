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
    /// 비교를 시작할 때마다 늘어난다. 줄 번호는 같은 비교 안에서만 통한다.
    private(set) var generation = 0
    /// 비교하는 두 폴더의 `FolderKey`. 비교를 시작하고 조금 뒤에 정해진다. 다른 작업이 그 안을 바꿨는지 보는 데 쓴다.
    private(set) var folderKeys: BothSides<String>?

    /// 상태나 결과가 바뀌었을 때. 인자는 줄이 바뀌었는지.
    var onChange: ((_ rowsChanged: Bool) -> Void)?

    private var cancellation = SearchCancellation()
    /// 확인했지만 아직 `comparison`에 넣지 않은 결과.
    private var matches: [Int: FolderContentMatch] = [:]
    private var nextApply: TimeInterval = 0

    var isRunning: Bool {
        if case .comparing = state { return true }
        return checking != nil
    }

    deinit { cancellation.cancel() }

    // MARK: - 시작과 중단

    func start(left: URL, right: URL) {
        let token = replaceToken()
        generation += 1
        comparison = nil
        folderKeys = nil
        state = .comparing(.init())
        onChange?(true)
        // 응답 없는 볼륨에서는 오래 멈출 수 있어 공용 스레드를 쓰지 않는다.
        run("Dachsniff.FolderCompare") { [weak self] in
            let keys = BothSides(left: left, right: right).map(FolderKey.of)
            self?.publish(token) { $0.folderKeys = keys }
            let result = Result {
                try FolderComparer(left: left, right: right, cancellation: token).run { progress in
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
        if case .comparing = state { state = .stopped }
        applyMatches()
        onChange?(false)
    }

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
        return cancellation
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
        matches = [:]
        nextApply = 0
        run("Dachsniff.FolderContents") { [weak self] in
            FolderContentChecker(comparison, cancellation: token) { matches, progress in
                self?.publish(token) { $0.receive(matches, progress) }
            }.run()
            self?.publish(token) { $0.finishChecking() }
        }
    }

    private func receive(_ new: [Int: FolderContentMatch], _ progress: FolderContentChecker.Progress) {
        matches.merge(new) { $1 }
        checking = progress
        if ProcessInfo.processInfo.systemUptime >= nextApply { applyMatches() }
        onChange?(false)
    }

    private func finishChecking() {
        checking = nil
        applyMatches()
        onChange?(false)
    }

    private func applyMatches() {
        guard !matches.isEmpty else { return }
        let start = ProcessInfo.processInfo.systemUptime
        comparison?.apply(matches)
        matches = [:]
        onChange?(true)
        // 줄이 아주 많으면 다시 그리는 데도 시간이 걸린다. 그 때문에 창이 버벅이지 않게 사이를 띄운다.
        let end = ProcessInfo.processInfo.systemUptime
        nextApply = end + max(0.5, (end - start) * 10)
    }
}
