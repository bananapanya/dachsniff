import Foundation
import DachsniffCore

/// 색인을 잠깐 켜고 지금의 폴더 크기를 읽는다. 이 객체를 들고 있는 동안 색인이 켜져 있다. 메인 스레드에서 쓴다.
final class FolderSizeReader {
    /// 색인이 준비됐다는데 아직 셀 수 없을 때(다시 훑기 직전 등) 다시 묻는 간격(초).
    private static let retryInterval: TimeInterval = 1

    private let index: SearchIndexService
    private let use: Observation
    private var statusObservation: Observation?
    private var completion: ((FolderSizeSample) -> Void)?
    private var isReading = false

    init(index: SearchIndexService) {
        self.index = index
        use = index.beginTemporaryUse()
        statusObservation = index.observeStatus { [weak self] _ in self?.readIfReady() }
    }

    /// 색인이 디스크와 맞춰지는 대로 한 번 읽어 메인 스레드에서 준다. 앞서 부탁한 것이 남아 있으면 이것으로 바꾼다.
    func read(completion: @escaping (FolderSizeSample) -> Void) {
        self.completion = completion
        readIfReady()
    }

    private func readIfReady() {
        guard completion != nil, !isReading, index.status.state == .ready else { return }
        isReading = true
        let engine = index.engine
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let sample = engine.folderSizeSample()
            DispatchQueue.main.async { self?.finish(sample) }
        }
    }

    private func finish(_ sample: FolderSizeSample?) {
        guard let sample else {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryInterval) { [weak self] in
                self?.isReading = false
                self?.readIfReady()
            }
            return
        }
        isReading = false
        let completion = self.completion
        self.completion = nil
        completion?(sample)
    }
}
