import Foundation
import FinderPlusCore

/// 여러 폴더의 크기를 동시에 세어 합계를 알린다. 계산은 `FolderSizeCalculator`가 백그라운드에서 하고
/// `onUpdate`는 메인 스레드에서 불린다. 메인 스레드에서만 쓴다.
final class FolderSizeAggregator {
    /// 현재까지의 합계와 모든 폴더 계산이 끝났는지.
    var onUpdate: ((_ totals: FolderSizeTotals, _ finished: Bool) -> Void)?

    private(set) var isRunning = false
    private var tasks: [FolderSizeTask] = []
    private var totals: [URL: FolderSizeTotals] = [:]
    private var pending = Set<URL>()

    deinit {
        tasks.forEach { $0.cancel() }
    }

    /// 이전 계산은 취소하고 새로 센다. 빈 배열이면 바로 끝난 것으로 알린다.
    func start(_ urls: [URL]) {
        cancel()
        pending = Set(urls)
        isRunning = !pending.isEmpty
        guard isRunning else {
            onUpdate?(FolderSizeTotals(), true)
            return
        }
        let calculator = FolderSizeCalculator()
        for url in pending {
            let task = calculator.start(
                url,
                progressInterval: 0.15,
                onProgress: { [weak self] in self?.record($0, for: url, finished: false) },
                completion: { [weak self] result in
                    guard case .finished(let final) = result else { return }
                    self?.record(final, for: url, finished: true)
                })
            tasks.append(task)
        }
    }

    func cancel() {
        tasks.forEach { $0.cancel() }
        tasks = []
        totals = [:]
        pending = []
        isRunning = false
    }

    private func record(_ value: FolderSizeTotals, for url: URL, finished: Bool) {
        // 취소 뒤 늦게 온 결과는 버린다.
        guard pending.contains(url) || totals[url] != nil else { return }
        totals[url] = value
        if finished { pending.remove(url) }
        isRunning = !pending.isEmpty
        onUpdate?(sum, !isRunning)
    }

    private var sum: FolderSizeTotals {
        totals.values.reduce(into: FolderSizeTotals()) { result, value in
            result.itemCount += value.itemCount
            result.logicalBytes += value.logicalBytes
            result.bytesOnDisk += value.bytesOnDisk
            result.unreadableCount += value.unreadableCount
        }
    }
}
