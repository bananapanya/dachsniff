import Foundation

// MARK: - 지난번에 열리지 않던 폴더

extension QuickSearchEngine {
    /// 곧 저장한다. 늦게 열린 폴더 수백 개(동의 하나로 한꺼번에 풀린 컨테이너 등)가 잇달아 끝나도
    /// 수백 MB 스냅샷을 한 번만 쓰도록 `delay`초 모은다. 작업 큐에서 부른다.
    func scheduleSave(after delay: TimeInterval = 5) {
        guard !isStopping, !saveScheduled else { return }
        saveScheduled = true
        workQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.saveScheduled = false
            if !self.isStopping, self.index.changeCount != self.savedChangeCount { self.saveNow() }
        }
    }

    /// 스냅샷에서 시작했을 때, 그 색인 때 열리지 않던 폴더(동의 대기 등)를 백그라운드에서 다시 읽어 본다.
    /// 그 폴더를 읽던 스레드는 지난 프로세스와 함께 사라졌기 때문이다. 아직도 멈추면 다시 미뤄 두고
    /// 열리는 대로 채운다(색인과 같은 방식). 작업 큐는 쓰지 않는다(오래 걸릴 수 있다).
    func retryPendingDirectories(_ paths: [String], in index: FileIndex) {
        guard !paths.isEmpty, !isStopping else { return }
        let work: [(IndexStore.ID, String)] = paths.compactMap { path in
            index.lookup(path: path).map { ($0, path) }
        }
        guard !work.isEmpty else { return }
        let builder = IndexBuilder(
            index: index, exclusions: configuration.exclusions, crossesVolumes: configuration.crossesVolumes
        )
        builder.qualityOfService = configuration.indexingQualityOfService
        builder.blockedDirectories = blocked
        builder.lister = directoryLister
        builder.onLateDirectory = { [weak self] late in self?.lateDirectoryFinished(late) }
        setRetryBuilder(builder)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let report = builder.indexContents(of: work, onProgress: nil)
            guard let self, !report.cancelled else { return }
            self.setRetryBuilder(nil)
            self.workQueue.async {
                self.updateStatus { $0.setBlocked(self.blocked.all) }
                if report.progress.entries > 0 { self.scheduleSave() }
            }
        }
    }
}
